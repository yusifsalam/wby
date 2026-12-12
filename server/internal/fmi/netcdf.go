package fmi

import (
	"encoding/binary"
	"errors"
	"fmt"
	"math"
)

// NetCDF classic types.
const (
	ncByte   = 1
	ncChar   = 2
	ncShort  = 3
	ncInt    = 4
	ncFloat  = 5
	ncDouble = 6
)

// NetCDF classic header tags.
const (
	ncTagDimension = 10
	ncTagVariable  = 11
	ncTagAttribute = 12
)

// ncFile is a NetCDF classic (CDF-1) or 64-bit offset (CDF-2) file held in
// memory. Only fixed-size variables can be read: FMI's downloads have no
// record dimension.
type ncFile struct {
	data []byte
	dims []ncDim
	vars []ncVar
}

type ncDim struct {
	name string
	size int
}

type ncVar struct {
	name   string
	dims   []int
	attrs  map[string]ncAttr
	typ    uint32
	offset uint64
}

type ncAttr struct {
	text string
	nums []float64
}

func readNetCDF(data []byte) (*ncFile, error) {
	if len(data) < 4 || string(data[:3]) != "CDF" || (data[3] != 1 && data[3] != 2) {
		return nil, errors.New("netcdf: not a classic NetCDF file")
	}
	r := &ncReader{data: data, pos: 4, wideOffsets: data[3] == 2}
	f := &ncFile{data: data}
	numRecs := r.u32()

	if tag, n := r.list(); tag == ncTagDimension {
		for range n {
			d := ncDim{name: r.name(), size: int(r.u32())}
			if d.size == 0 && numRecs > 0 {
				return nil, errors.New("netcdf: record variables are not supported")
			}
			f.dims = append(f.dims, d)
		}
	}
	r.attrs()
	if tag, n := r.list(); tag == ncTagVariable {
		for range n {
			v := ncVar{name: r.name()}
			for range r.u32() {
				id := int(r.u32())
				if id >= len(f.dims) {
					return nil, fmt.Errorf("netcdf: variable %q has an unknown dimension", v.name)
				}
				v.dims = append(v.dims, id)
			}
			v.attrs = r.attrs()
			v.typ = r.u32()
			r.u32()
			if r.wideOffsets {
				v.offset = r.u64()
			} else {
				v.offset = uint64(r.u32())
			}
			f.vars = append(f.vars, v)
		}
	}
	if r.err != nil {
		return nil, r.err
	}
	return f, nil
}

func (f *ncFile) variable(name string) *ncVar {
	for i := range f.vars {
		if f.vars[i].name == name {
			return &f.vars[i]
		}
	}
	return nil
}

// shape is the variable's dimension sizes.
func (f *ncFile) shape(v *ncVar) []int {
	out := make([]int, len(v.dims))
	for i, id := range v.dims {
		out[i] = f.dims[id].size
	}
	return out
}

func (f *ncFile) dimName(v *ncVar, i int) string {
	return f.dims[v.dims[i]].name
}

// values reads a numeric variable as float64s. Fill values stay as stored.
func (f *ncFile) values(v *ncVar) ([]float64, error) {
	size := map[uint32]int{ncByte: 1, ncShort: 2, ncInt: 4, ncFloat: 4, ncDouble: 8}[v.typ]
	if size == 0 {
		return nil, fmt.Errorf("netcdf: variable %q is not numeric", v.name)
	}
	n := 1
	for _, d := range f.shape(v) {
		n *= d
	}
	end := v.offset + uint64(n*size)
	if end > uint64(len(f.data)) {
		return nil, fmt.Errorf("netcdf: variable %q runs past the end of the file", v.name)
	}
	raw := f.data[v.offset:end]
	out := make([]float64, n)
	for i := range out {
		b := raw[i*size:]
		switch v.typ {
		case ncByte:
			out[i] = float64(int8(b[0]))
		case ncShort:
			out[i] = float64(int16(binary.BigEndian.Uint16(b)))
		case ncInt:
			out[i] = float64(int32(binary.BigEndian.Uint32(b)))
		case ncFloat:
			out[i] = float64(math.Float32frombits(binary.BigEndian.Uint32(b)))
		case ncDouble:
			out[i] = math.Float64frombits(binary.BigEndian.Uint64(b))
		}
	}
	return out, nil
}

// float32s reads a float variable with its fill value as NaN.
func (f *ncFile) float32s(v *ncVar) ([]float32, error) {
	if v.typ != ncFloat {
		return nil, fmt.Errorf("netcdf: variable %q is not float", v.name)
	}
	n := 1
	for _, d := range f.shape(v) {
		n *= d
	}
	end := v.offset + uint64(n*4)
	if end > uint64(len(f.data)) {
		return nil, fmt.Errorf("netcdf: variable %q runs past the end of the file", v.name)
	}
	fill := float32(math.NaN())
	hasFill := false
	if a, ok := v.attrs["_FillValue"]; ok && len(a.nums) > 0 {
		fill, hasFill = float32(a.nums[0]), true
	}
	raw := f.data[v.offset:end]
	out := make([]float32, n)
	for i := range out {
		val := math.Float32frombits(binary.BigEndian.Uint32(raw[i*4:]))
		if hasFill && val == fill {
			val = float32(math.NaN())
		}
		out[i] = val
	}
	return out, nil
}

type ncReader struct {
	data        []byte
	pos         int
	wideOffsets bool
	err         error
}

func (r *ncReader) take(n int) []byte {
	if r.err != nil {
		return nil
	}
	if n < 0 || r.pos+n > len(r.data) {
		r.err = errors.New("netcdf: header runs past the end of the file")
		return nil
	}
	b := r.data[r.pos : r.pos+n]
	r.pos += n
	return b
}

func (r *ncReader) u32() uint32 {
	b := r.take(4)
	if b == nil {
		return 0
	}
	return binary.BigEndian.Uint32(b)
}

func (r *ncReader) u64() uint64 {
	b := r.take(8)
	if b == nil {
		return 0
	}
	return binary.BigEndian.Uint64(b)
}

// padded reads n bytes and skips the padding to the next 4-byte boundary.
func (r *ncReader) padded(n int) []byte {
	b := r.take(n)
	r.take((4 - n%4) % 4)
	return b
}

func (r *ncReader) name() string {
	return string(r.padded(int(r.u32())))
}

// list reads a header list's tag and length; an absent list is tag 0.
func (r *ncReader) list() (uint32, uint32) {
	tag, n := r.u32(), r.u32()
	if n > uint32(len(r.data)) {
		r.err = errors.New("netcdf: header list is too long")
		return 0, 0
	}
	return tag, n
}

func (r *ncReader) attrs() map[string]ncAttr {
	out := map[string]ncAttr{}
	tag, n := r.list()
	if tag != ncTagAttribute {
		return out
	}
	for range n {
		name := r.name()
		typ := r.u32()
		count := int(r.u32())
		size := map[uint32]int{ncByte: 1, ncChar: 1, ncShort: 2, ncInt: 4, ncFloat: 4, ncDouble: 8}[typ]
		if size == 0 {
			r.err = fmt.Errorf("netcdf: attribute %q has unknown type %d", name, typ)
			return out
		}
		raw := r.padded(count * size)
		if r.err != nil {
			return out
		}
		var a ncAttr
		if typ == ncChar {
			a.text = string(raw)
		} else {
			tmp := ncFile{data: raw, dims: []ncDim{{size: count}}}
			a.nums, _ = tmp.values(&ncVar{name: name, dims: []int{0}, typ: typ})
		}
		out[name] = a
	}
	return out
}
