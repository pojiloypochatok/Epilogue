package sftp

import (
	"context"
	"errors"
	"net"
	"time"

	sftplib "github.com/pkg/sftp"
	"golang.org/x/crypto/ssh"
)

func Connect(ctx context.Context, address string, config *ssh.ClientConfig) (*Source, error) {
	dialer := net.Dialer{Timeout: config.Timeout}
	socket, err := dialer.DialContext(ctx, "tcp", address)
	if err != nil {
		return nil, err
	}
	stop := context.AfterFunc(ctx, func() { socket.Close() })
	defer stop()
	if config.Timeout > 0 {
		if err := socket.SetDeadline(time.Now().Add(config.Timeout)); err != nil {
			return nil, errors.Join(err, socket.Close())
		}
	}
	connection, channels, requests, err := ssh.NewClientConn(socket, address, config)
	if err != nil {
		return nil, errors.Join(err, socket.Close())
	}
	client := ssh.NewClient(connection, channels, requests)
	files, err := sftplib.NewClient(client, sftplib.UseConcurrentReads(true))
	if err != nil {
		return nil, errors.Join(err, client.Close())
	}
	source := &Source{client: files, connection: client}
	if err := ctx.Err(); err != nil {
		return nil, errors.Join(err, source.Close())
	}
	if !stop() {
		return nil, errors.Join(ctx.Err(), source.Close())
	}
	if err := socket.SetDeadline(time.Time{}); err != nil {
		return nil, errors.Join(err, source.Close())
	}
	return source, nil
}

func (s *Source) Close() error {
	s.closeOnce.Do(func() { s.closeErr = errors.Join(s.client.Close(), s.connection.Close()) })
	return s.closeErr
}
