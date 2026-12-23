package core

import (
	"context"
	"io"
)

type Entry struct {
	Time    string `json:"time"`
	Level   string `json:"level"`
	File    string `json:"file"`
	Message string `json:"message"`
	Raw     string `json:"raw"`
}

type File struct {
	Path       string
	Size       int64
	Format     Format
	ModifiedNS int64
}

type Format uint8

const (
	FormatLines Format = iota
	FormatJSON
)

type Source interface {
	Walk(context.Context, string, func(File) error, func(ScanProgress)) error
	Open(context.Context, string) (ReadFile, error)
	Stat(context.Context, string) (File, error)
}

type ReadFile interface {
	io.ReaderAt
	io.Closer
}

type ScanOptions struct {
	MaxFiles       int
	LinesPerFile   int
	MaxFileBytes   int64
	IOWorkers      int
	ParseWorkers   int
	Cache          CacheOptions
	MaxResultBytes int64
	OnProgress     func(ScanProgress)
}

type CacheOptions struct {
	Directory string
	Namespace string
}

func DefaultScanOptions() ScanOptions {
	return ScanOptions{LinesPerFile: DefaultTailLines, MaxFileBytes: DefaultMaxFileBytes, IOWorkers: DefaultIOWorkers}
}

type ScanPhase string

const (
	PhaseScanning    ScanPhase = "scanning"
	PhaseReading     ScanPhase = "reading"
	PhaseDirectory   ScanPhase = "directory"
	PhaseDiscovering ScanPhase = "discovering"
)

type ScanProgress struct {
	Phase         ScanPhase
	Current       int
	Total         int
	Path          string
	BytesRead     int64
	Entries       int
	Failed        int
	Discovered    int
	DiscoveryDone bool
	CacheHits     int
}
