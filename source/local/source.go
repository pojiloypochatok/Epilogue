package local

import (
	"context"
	"fmt"
	"io/fs"
	"log-explorer/core"
	"os"
	"path/filepath"
)

type Source struct{}

func (s Source) Walk(ctx context.Context, root string, emit func(core.File) error, progress func(core.ScanProgress)) error {
	absolute, err := filepath.Abs(root)
	if err != nil {
		return err
	}
	found := 0
	err = filepath.WalkDir(absolute, func(name string, entry fs.DirEntry, walkErr error) error {
		if err := ctx.Err(); err != nil {
			return err
		}
		if walkErr != nil {
			return fmt.Errorf("walk %s: %w", name, walkErr)
		}
		if entry.IsDir() {
			if progress != nil {
				progress(core.ScanProgress{Phase: core.PhaseDirectory, Current: found, Path: name})
			}
			return nil
		}
		if !entry.Type().IsRegular() {
			return nil
		}
		info, err := entry.Info()
		if err != nil {
			return fmt.Errorf("stat %s: %w", name, err)
		}
		file := core.File{Path: filepath.ToSlash(name), Size: info.Size(), Format: core.FormatForPath(filepath.ToSlash(name)), ModifiedNS: info.ModTime().UnixNano()}
		found++
		if err := emit(file); err != nil {
			return err
		}
		if progress != nil {
			progress(core.ScanProgress{Phase: core.PhaseDiscovering, Current: found, Path: name})
		}
		return nil
	})
	return err
}

func (s Source) Open(ctx context.Context, name string) (core.ReadFile, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	return os.Open(filepath.FromSlash(name))
}

func (s Source) Stat(ctx context.Context, name string) (core.File, error) {
	if err := ctx.Err(); err != nil {
		return core.File{}, err
	}
	absolute, err := filepath.Abs(name)
	if err != nil {
		return core.File{}, err
	}
	info, err := os.Lstat(absolute)
	if err != nil {
		return core.File{}, err
	}
	if !info.Mode().IsRegular() {
		return core.File{}, core.ErrNotRegularFile
	}
	return core.File{Path: filepath.ToSlash(absolute), Size: info.Size(), Format: core.FormatForPath(filepath.ToSlash(absolute)), ModifiedNS: info.ModTime().UnixNano()}, nil
}
