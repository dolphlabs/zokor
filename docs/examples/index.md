# Examples

> Complete zokor services to read and run: a first HTTP service, a chat room, and one that keeps its rules apart from its storage.

- [Hello service](hello.md): Routes, settings, errors, request bodies and uploads in one file, with a small client that calls each of them. Run `make example`.
- [Chat service](chat.md): One chat room shared by WebSocket and Socket.IO clients, with names, joining, leaving and replies. Run `make example-chat`.
- [Ports and fakes](ports.md): A stock service that keeps its rules apart from its storage, so tests can swap the database for a fake. Run `make example-ports`.
