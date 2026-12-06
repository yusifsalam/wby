// Package push decides which notifications the registered devices are due
// and sends them through Apple's push service.
package push

import (
	"time"

	"wby/internal/apns"
	"wby/internal/aurora"
	"wby/internal/warnings"
	"wby/internal/weather"
)

// The kinds of notification, as recorded for a device once sent.
const (
	KindWarning   = "warning"
	KindRainStart = "rain_start"
	KindRainStop  = "rain_stop"
	KindAurora    = "aurora"
	KindSummary   = "summary"
)

// Place is one place a device follows and what it wants to hear about it.
type Place struct {
	// ID is the device's name for the place, sent back with a notification
	// so the app can open it.
	ID   string
	Name string
	Lat  float64
	Lon  float64
	// WarningSeverity is the least severe warning to notify of; zero for
	// none.
	WarningSeverity warnings.Severity
	// WarningMarine adds the warnings of sea areas close by.
	WarningMarine bool
	RainStart     bool
	RainStop      bool
	// AuroraLevel is the lowest aurora chance to notify of; None for never.
	AuroraLevel aurora.Level
	// SummaryMinute is when the daily forecast goes out, in minutes after
	// local midnight; nil for never.
	SummaryMinute *int
}

// Enabled reports whether the place asks for any notification.
func (p Place) Enabled() bool {
	return p.WarningSeverity > 0 || p.RainStart || p.RainStop || p.AuroraLevel > aurora.None || p.SummaryMinute != nil
}

// Device is one registered device and the places it follows, in the order
// the app lists them.
type Device struct {
	Token       string
	Environment apns.Environment
	Places      []Place
}

// Target is a place of a device that may be due a notification.
type Target struct {
	Token       string
	Environment apns.Environment
	Place       Place
}

// WarningTarget is a warning not yet sent to a device, with one of the
// device's places it applies to.
type WarningTarget struct {
	Target
	Alert warnings.Alert
}

// RainTarget is a place followed for rain, with when its device was last
// told of rain starting and stopping there; zero for never.
type RainTarget struct {
	Target
	StartSentAt time.Time
	StopSentAt  time.Time
}

var placeLocation = mustLoadLocation(weather.DefaultPlaceTimezone)

func mustLoadLocation(name string) *time.Location {
	loc, err := time.LoadLocation(name)
	if err != nil {
		panic(err)
	}
	return loc
}

// LocalDay returns the calendar day at the places, as yyyy-mm-dd, and the
// minutes since its midnight.
func LocalDay(now time.Time) (day string, minute int) {
	local := now.In(placeLocation)
	return local.Format(time.DateOnly), local.Hour()*60 + local.Minute()
}

// Night returns the day the current night belongs to, as yyyy-mm-dd: a
// night runs from noon to noon.
func Night(now time.Time) string {
	return now.In(placeLocation).Add(-12 * time.Hour).Format(time.DateOnly)
}

// SummaryKey is what a daily summary of a place is recorded under.
func SummaryKey(placeID, day string) string {
	return placeID + "|" + day
}

// AuroraKey is what an aurora notification of a place is recorded under.
func AuroraKey(placeID, night string) string {
	return placeID + "|" + night
}
