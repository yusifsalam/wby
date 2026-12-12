package main

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"path/filepath"
	"sync"
	"syscall"
	"time"
	_ "time/tzdata"

	"wby/internal/airquality"
	"wby/internal/api"
	"wby/internal/apns"
	"wby/internal/aurora"
	"wby/internal/config"
	"wby/internal/fetcher"
	"wby/internal/fmi"
	"wby/internal/grib"
	"wby/internal/noaa"
	"wby/internal/push"
	"wby/internal/store"
	"wby/internal/warnings"
	"wby/internal/weather"
)

const (
	shutdownGrace = 10 * time.Second
	// maxObservationAge is how old the newest observation may get before the
	// service reports itself not ready.
	maxObservationAge = 30 * time.Minute
	maxRadarFrameAge  = 20 * time.Minute
	maxRIndexAge      = 20 * time.Minute
	maxWarningsAge    = 20 * time.Minute
	maxAirQualityAge  = 45 * time.Minute
	// maxAirQualityRunAge allows for SILAM's one run a day and its delay.
	maxAirQualityRunAge = 36 * time.Hour

	forecastPruneInterval = time.Hour
)

func main() {
	logger := slog.New(slog.NewJSONHandler(os.Stdout, &slog.HandlerOptions{
		Level: slog.LevelInfo,
	}))
	slog.SetDefault(logger)

	if err := run(logger); err != nil {
		slog.Error("server exited", "err", err)
		os.Exit(1)
	}
	slog.Info("server stopped")
}

func run(logger *slog.Logger) error {
	cfg, err := config.Load()
	if err != nil {
		return err
	}
	slog.Info("configuration loaded", "config", cfg)
	if cfg.FMIAPIKey == "" {
		slog.Warn("FMI_API_KEY is not set: UV forecasts are disabled")
	}

	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()

	db, err := store.New(ctx, cfg.DatabaseURL)
	if err != nil {
		return fmt.Errorf("connect to database: %w", err)
	}
	defer db.Close()

	fmiClient := fmi.NewClientWithDownload(cfg.FMIBaseURL, cfg.FMIAPIKey, cfg.FMITimeseriesURL, cfg.FMIDownloadURL)

	svc := weather.NewService(db, fmiClient, cfg.ForecastCacheTTL)
	svc.SetGribTemperatureSource(grib.New(cfg.GribsvcURL, cfg.GribFilename, cfg.GribTempParam, cfg.GribStep))
	svc.SetGribPrecipitationSource(grib.NewPrecipitation(cfg.GribsvcURL, cfg.GribFilename, cfg.GribPrecipParam, cfg.GribPrecipStep))
	svc.SetGribFile(filepath.Join(cfg.GRIBDataDir, cfg.GribFilename))
	var radarGrib *grib.Client
	if cfg.RadarFetchEnable {
		radarGrib = grib.NewRadar(cfg.GribsvcURL, cfg.RadarGridStep)
		svc.SetRadarPrecipitationSource(radarGrib)
	}

	var notifier *push.Notifier
	if cfg.PushEnable {
		notifier = push.NewNotifier(db, apns.New(cfg.APNSKey, cfg.APNSKeyID, cfg.APNSTeamID, cfg.APNSTopic), svc)
	}

	f := fetcher.New(fmiClient, db)
	var loops sync.WaitGroup
	start := func(name string, loop func(context.Context)) {
		loops.Add(1)
		go func() {
			defer loops.Done()
			fetcher.Supervise(ctx, name, loop)
		}()
	}
	start("observations", func(ctx context.Context) {
		f.RunObservationLoop(ctx, cfg.ObservationInterval)
	})
	start("forecast-prune", func(ctx context.Context) {
		fetcher.RunForecastPruneLoop(ctx, forecastPruneInterval, db.PruneHourlyForecasts)
	})
	if cfg.GribFetchEnable {
		start("grib", func(ctx context.Context) {
			f.RunGribLoop(ctx, fetcher.GribJob{
				DataDir:  cfg.GRIBDataDir,
				Filename: cfg.GribFilename,
				Producer: cfg.GribProducer,
				Params:   cfg.GribParams,
				BBox:     cfg.GribBBox,
			}, cfg.GribInterval, svc.WarmGribGrids)
		})
	}
	if cfg.RadarFetchEnable {
		start("radar", func(ctx context.Context) {
			f.RunRadarLoop(ctx, fetcher.RadarJob{
				DataDir: cfg.GRIBDataDir,
				BBox:    cfg.RadarBBox,
				Width:   cfg.RadarWidth,
				Height:  cfg.RadarHeight,
				Span:    cfg.RadarFrameSpan,
				Source:  radarSource(cfg, cfg.RadarSource),
				Compare: radarSource(cfg, cfg.RadarCompareSource),
				Ingest:  radarGrib,
				Nowcast: svc,
			}, func(ctx context.Context) {
				svc.WarmRadarGrids(ctx)
				svc.WarmNowcastGrids(ctx)
				if notifier != nil {
					notifier.Rain(ctx)
				}
			})
		})
	}

	var auroraFetcher *fetcher.AuroraFetcher
	if cfg.AuroraFetchEnable {
		feed := &aurora.Feed{}
		svc.SetAurora(db, feed)
		auroraFetcher = fetcher.NewAuroraFetcher(fmiClient, db, noaa.NewClient(cfg.NOAASWPCURL), feed)
		if notifier != nil {
			auroraFetcher.OnRIndex(notifier.Aurora)
		}
		start("aurora-rindex", auroraFetcher.RunRIndexLoop)
		start("aurora-ovation", auroraFetcher.RunOvationLoop)
		start("aurora-kp", auroraFetcher.RunKpLoop)
	}

	var warningsFeed *warnings.Feed
	if cfg.WarningsFetchEnable {
		warningsFeed = &warnings.Feed{}
		svc.SetWarnings(db, warningsFeed)
		warningsFetcher := fetcher.NewWarningsFetcher(fmi.NewCAPClient(cfg.FMIAlertsURL), db, warningsFeed)
		if notifier != nil {
			warningsFetcher.OnChecked(notifier.Warnings)
		}
		start("warnings", warningsFetcher.RunLoop)
	}

	var airQualityFetcher *fetcher.AirQualityFetcher
	var airQualityGrid *airquality.GridFeed
	if cfg.AirQualityFetchEnable {
		svc.SetAirQuality(db, fmiClient)
		airQualityFetcher = fetcher.NewAirQualityFetcher(fmiClient, db)
		start("air-quality", airQualityFetcher.RunLoop)
		airQualityGrid = &airquality.GridFeed{}
		svc.SetAirQualityMap(airQualityGrid, db)
		start("air-quality-grid", fetcher.NewAirQualityGridFetcher(fmiClient, airQualityGrid).RunLoop)
	}

	if notifier != nil {
		start("push", notifier.Run)
	}

	mux := http.NewServeMux()
	handler := api.NewHandler(svc)
	if notifier != nil {
		handler.SetPush(db)
	}
	handler.SetHealthChecks(healthChecks(cfg, db, f, svc, auroraFetcher, warningsFeed, airQualityFetcher, airQualityGrid)...)
	handler.RegisterRoutes(mux)

	srv := &http.Server{
		Addr: ":" + cfg.Port,
		Handler: api.Chain(mux,
			api.AccessLog,
			api.Recover,
			api.Timeout(cfg.RequestTimeout),
			api.NewRequestSignatureMiddleware(cfg.ClientSecrets, cfg.RequestSignatureMaxAge),
		),
		ErrorLog: slog.NewLogLogger(logger.Handler(), slog.LevelError),
		// ReadHeaderTimeout guards against slow-loris; the body read is bounded
		// separately so it doesn't also cap idle keep-alive connections.
		ReadHeaderTimeout: 5 * time.Second,
		WriteTimeout:      cfg.RequestTimeout + 3*time.Second,
		// IdleTimeout must be set explicitly: when zero it defaults to
		// ReadTimeout, which would slam idle keep-alive connections shut after a
		// few seconds. Node's fetch (undici) pools and reuses sockets, so an
		// aggressive server-side close races client reuse and surfaces as
		// intermittent "other side closed" errors. Keep it comfortably longer
		// than any client keep-alive so the client always recycles first.
		IdleTimeout: 120 * time.Second,
	}

	listenErr := make(chan error, 1)
	go func() {
		slog.Info("server starting", "port", cfg.Port)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			listenErr <- err
		}
	}()

	quit := make(chan os.Signal, 1)
	signal.Notify(quit, syscall.SIGINT, syscall.SIGTERM)
	var runErr error
	select {
	case sig := <-quit:
		slog.Info("shutting down", "signal", sig.String())
	case err := <-listenErr:
		runErr = fmt.Errorf("listen: %w", err)
	}

	cancel()
	shutdownCtx, shutdownCancel := context.WithTimeout(context.Background(), shutdownGrace)
	defer shutdownCancel()
	if err := srv.Shutdown(shutdownCtx); err != nil {
		slog.Warn("requests still in flight at shutdown", "err", err)
	}

	stopped := make(chan struct{})
	go func() {
		loops.Wait()
		close(stopped)
	}()
	select {
	case <-stopped:
	case <-shutdownCtx.Done():
		slog.Warn("background loops still running at shutdown")
	}
	return runErr
}

func healthChecks(cfg config.Config, db *store.Store, f *fetcher.Fetcher, svc *weather.Service, a *fetcher.AuroraFetcher, w *warnings.Feed, aq *fetcher.AirQualityFetcher, aqGrid *airquality.GridFeed) []api.HealthCheck {
	checks := []api.HealthCheck{
		{
			Name:     "database",
			Critical: true,
			Probe: func(ctx context.Context) api.HealthResult {
				if err := db.Ping(ctx); err != nil {
					slog.Warn("readiness: database ping failed", "err", err)
					return api.HealthResult{Detail: "ping failed"}
				}
				return api.HealthResult{OK: true}
			},
		},
		{
			Name:     "observations",
			Critical: true,
			Probe: func(context.Context) api.HealthResult {
				return api.FreshnessResult(f.Status().NewestObservationAt, maxObservationAge, time.Now())
			},
		},
	}
	if cfg.GribFetchEnable {
		checks = append(checks, api.HealthCheck{
			Name: "grib",
			Probe: func(context.Context) api.HealthResult {
				return api.FreshnessResult(svc.GribWarmedAt(), 2*cfg.GribInterval, time.Now())
			},
		})
	}
	if cfg.RadarFetchEnable {
		checks = append(checks, api.HealthCheck{
			Name: "radar",
			Probe: func(context.Context) api.HealthResult {
				return api.FreshnessResult(svc.NewestRadarGridAt(), maxRadarFrameAge, time.Now())
			},
		})
	}
	if a != nil {
		checks = append(checks, api.HealthCheck{
			Name: "aurora",
			Probe: func(context.Context) api.HealthResult {
				return api.FreshnessResult(a.NewestRIndexAt(), maxRIndexAge, time.Now())
			},
		})
	}
	if w != nil {
		checks = append(checks, api.HealthCheck{
			Name: "warnings",
			Probe: func(context.Context) api.HealthResult {
				return api.FreshnessResult(w.CheckedAt(), maxWarningsAge, time.Now())
			},
		})
	}
	if aq != nil {
		checks = append(checks, api.HealthCheck{
			Name: "air_quality",
			Probe: func(context.Context) api.HealthResult {
				return api.FreshnessResult(aq.FetchedAt(), maxAirQualityAge, time.Now())
			},
		})
	}
	if aqGrid != nil {
		checks = append(checks, api.HealthCheck{
			Name: "air_quality_model",
			Probe: func(context.Context) api.HealthResult {
				return api.FreshnessResult(aqGrid.Origin(), maxAirQualityRunAge, time.Now())
			},
		})
	}
	return checks
}

// radarSource builds the configured radar source; nil for "" (no source).
func radarSource(cfg config.Config, name string) fetcher.RadarSource {
	switch name {
	case "wms":
		return fmi.NewRadarWMSClient(cfg.RadarWMSURL, cfg.RadarLayer, cfg.RadarBBox, cfg.RadarWidth, cfg.RadarHeight)
	case "s3":
		return fmi.NewRadarS3Client(cfg.RadarS3URL, cfg.RadarZRA, cfg.RadarZRB)
	}
	return nil
}
