package main

import (
	"context"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"golang.org/x/crypto/ssh"
	"golang.org/x/crypto/ssh/knownhosts"
	"log-explorer/core"
	"log-explorer/source/local"
	"log-explorer/source/sftp"
)

type target struct {
	Kind           string
	Host           string
	Port           int
	User           string
	Password       string
	Key            string
	Passphrase     string
	TrustedHostKey string
}

func (t target) connect(ctx context.Context) (core.Source, *sftp.Source, string, error) {
	switch t.Kind {
	case "local":
		return local.Source{}, nil, "local", nil
	case "sftp":
	default:
		return nil, nil, "", errors.New("unknown source type")
	}
	host := strings.Trim(strings.TrimSpace(t.Host), "[]")
	if host == "" || t.User == "" || t.Port < 1 || t.Port > 65535 {
		return nil, nil, "", errors.New("SFTP requires a host, user and port (1–65535)")
	}
	homeDir, err := os.UserHomeDir()
	if err != nil {
		return nil, nil, "", fmt.Errorf("locate SSH directory: %w", err)
	}
	hostKey, err := knownhosts.New(filepath.Join(homeDir, ".ssh", "known_hosts"))
	if errors.Is(err, os.ErrNotExist) {
		hostKey = func(string, net.Addr, ssh.PublicKey) error { return &knownhosts.KeyError{} }
		err = nil
	}
	if err != nil {
		return nil, nil, "", fmt.Errorf("load known_hosts: %w", err)
	}
	verifyHostKey := func(hostname string, remote net.Addr, key ssh.PublicKey) error {
		err := hostKey(hostname, remote, key)
		var unknown *knownhosts.KeyError
		if !errors.As(err, &unknown) || len(unknown.Want) != 0 {
			return err
		}
		fingerprint := ssh.FingerprintSHA256(key)
		if t.TrustedHostKey == fingerprint {
			return nil
		}
		return fmt.Errorf("LOGFINDER_UNKNOWN_HOST_KEY=%s", fingerprint)
	}
	var methods []ssh.AuthMethod
	if t.Key != "" {
		data, err := os.ReadFile(t.Key)
		if err != nil {
			return nil, nil, "", fmt.Errorf("read SSH private key: %w", err)
		}
		var signer ssh.Signer
		if t.Passphrase == "" {
			signer, err = ssh.ParsePrivateKey(data)
		} else {
			signer, err = ssh.ParsePrivateKeyWithPassphrase(data, []byte(t.Passphrase))
		}
		if err != nil {
			return nil, nil, "", fmt.Errorf("parse SSH private key: %w", err)
		}
		methods = append(methods, ssh.PublicKeys(signer))
	}
	if t.Password != "" {
		methods = append(methods, ssh.Password(t.Password))
	}
	if len(methods) == 0 {
		return nil, nil, "", errors.New("provide a password or private key")
	}
	address := net.JoinHostPort(host, strconv.Itoa(t.Port))
	remote, err := sftp.Connect(ctx, address, &ssh.ClientConfig{
		User: t.User, Auth: methods, HostKeyCallback: verifyHostKey, Timeout: 15 * time.Second,
	})
	if err != nil {
		return nil, nil, "", fmt.Errorf("connect to %s: %w", address, err)
	}
	return remote, remote, "ssh://" + t.User + "@" + address, nil
}

type discoveredSource struct {
	core.Source
	files []string
}

func (s *discoveredSource) Walk(ctx context.Context, root string, emit func(core.File) error, progress func(core.ScanProgress)) error {
	return s.Source.Walk(ctx, root, func(file core.File) error {
		if core.LooksLikeLog(file.Path) {
			s.files = append(s.files, file.Path)
		}
		return emit(file)
	}, progress)
}
