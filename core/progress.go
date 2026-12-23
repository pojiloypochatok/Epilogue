package core

import "sync/atomic"

type scanMetrics struct {
	bytes         atomic.Int64
	total         atomic.Int64
	current       atomic.Int64
	discovered    atomic.Int64
	entries       atomic.Int64
	failed        atomic.Int64
	cacheHits     atomic.Int64
	discoveryDone atomic.Bool
	path          atomic.Pointer[string]
}

func (s *scanMetrics) snapshot(root string) ScanProgress {
	p := ScanProgress{Phase: PhaseScanning, Current: int(s.current.Load()), Total: int(s.total.Load()), Discovered: int(s.discovered.Load()), BytesRead: s.bytes.Load(), Entries: int(s.entries.Load()), Failed: int(s.failed.Load()), CacheHits: int(s.cacheHits.Load()), DiscoveryDone: s.discoveryDone.Load(), Path: root}
	if p.DiscoveryDone {
		p.Phase = PhaseReading
	}
	if path := s.path.Load(); path != nil {
		p.Path = *path
	}
	return p
}
