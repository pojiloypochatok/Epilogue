package sftp

import (
	"context"
	"fmt"
	"path"
	"sync"

	sftplib "github.com/pkg/sftp"
	"golang.org/x/crypto/ssh"
	"log-explorer/core"
)

type Source struct {
	client     *sftplib.Client
	connection *ssh.Client
	closeOnce  sync.Once
	closeErr   error
}

func (s *Source) Walk(ctx context.Context, root string, emit func(core.File) error, progress func(core.ScanProgress)) error {
	found := 0
	dirs := []string{root}
	for len(dirs) > 0 {
		if err := ctx.Err(); err != nil {
			return err
		}
		dir := dirs[len(dirs)-1]
		dirs = dirs[:len(dirs)-1]
		if progress != nil {
			progress(core.ScanProgress{Phase: core.PhaseDirectory, Current: found, Path: dir})
		}
		entries, err := s.client.ReadDirContext(ctx, dir)
		if err != nil {
			return fmt.Errorf("read directory %s: %w", dir, err)
		}
		for _, info := range entries {
			name := path.Join(dir, info.Name())
			if info.IsDir() {
				dirs = append(dirs, name)
				continue
			}
			if !info.Mode().IsRegular() {
				continue
			}
			file := core.File{Path: name, Size: info.Size(), Format: core.FormatForPath(name), ModifiedNS: info.ModTime().UnixNano()}
			found++
			if err := emit(file); err != nil {
				return err
			}
			if progress != nil {
				progress(core.ScanProgress{Phase: core.PhaseDiscovering, Current: found, Path: name})
			}
		}
	}
	return nil
}

func (s *Source) Open(ctx context.Context, name string) (core.ReadFile, error) {
	if err := ctx.Err(); err != nil {
		return nil, err
	}
	return s.client.Open(name)
}

func (s *Source) Stat(ctx context.Context, name string) (core.File, error) {
	if err := ctx.Err(); err != nil {
		return core.File{}, err
	}
	info, err := s.client.Lstat(name)
	if err != nil {
		return core.File{}, err
	}
	if !info.Mode().IsRegular() {
		return core.File{}, core.ErrNotRegularFile
	}
	return core.File{Path: path.Clean(name), Size: info.Size(), Format: core.FormatForPath(name), ModifiedNS: info.ModTime().UnixNano()}, nil
}
