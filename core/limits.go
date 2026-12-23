package core

import "time"

const (
	DefaultResultBytes  = 128 * 1024 * 1024
	DefaultMaxFileBytes = 1024 * 1024 * 1024
	DefaultTailLines    = 250
	DefaultIOWorkers    = 8
	MaxWorkers          = 64
	MaxRecordBytes      = 16 * 1024 * 1024
	MaxPageRecords      = 4096
	MaxPageBytes        = 16 * 1024 * 1024
	MaxTailBytes        = 16 * 1024 * 1024
	maxLineBytes        = MaxRecordBytes
	tailBlockBytes      = 256 * 1024
	indexHeaderBytes    = 64
	indexRecordBytes    = 16
	indexMagic          = "LOGIDX01"
	maxErrorSamples     = 32
	progressInterval    = 100 * time.Millisecond
)
