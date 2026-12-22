SLANGC ?= slangc
TESTFLAGS ?=

.PHONY: test test-focused test-packages example example-ports check snippets demo api api-check docs docs-check cli cli-test templates templates-check

# Every package dir is listed explicitly: a new package without its own
# line here is a package with no tests, and that fails review.
# TESTFLAGS: CI passes `-v --keep`, so a crash names the last test that
# passed and leaves the runner binary to resolve its pc against.
test: test-focused test-packages

# The WebSocket, Socket.IO and TLS tests on their own, then the WebSocket
# tests under ASan. Each line builds the whole suite again (4-5 min on CI's
# Linux runners), so CI runs these in a job beside the packages.
#
# ASan's options are the ones slang's tests/sanitize.sh uses: with its fake
# stack on (GCC's default on Linux) the runtime cannot tell that a panic is
# inside a protected call, and leaks are --mem-verify's to report.
ASAN_ENV = ASAN_OPTIONS=detect_stack_use_after_return=0:detect_leaks=0

test-focused:
	$(SLANGC) test zokor --run test_ws_ $(TESTFLAGS)
	$(SLANGC) test zokor --run test_sio_ $(TESTFLAGS)
	$(SLANGC) test zokor --run tls $(TESTFLAGS)
	$(ASAN_ENV) SLANG_DEV=1 $(SLANGC) test zokor --asan --run test_ws_ $(TESTFLAGS)

test-packages:
	$(SLANGC) test zokor $(TESTFLAGS)
	$(SLANGC) test zokor/internal/path $(TESTFLAGS)
	$(SLANGC) test zokor/internal/envfile $(TESTFLAGS)
	$(SLANGC) test zokor/internal/validate $(TESTFLAGS)
	$(SLANGC) test zokor/internal/multipart $(TESTFLAGS)
	$(SLANGC) test zokor/internal/ws $(TESTFLAGS)
	$(SLANGC) test zokor/internal/sio $(TESTFLAGS)
	$(SLANGC) test zokor/internal/migration $(TESTFLAGS)
	$(SLANGC) test zokor/internal/trace $(TESTFLAGS)
	$(SLANGC) test zokor/internal/openapi $(TESTFLAGS)
	$(SLANGC) test zokor/internal/accept $(TESTFLAGS)
	$(SLANGC) test zokor/internal/location $(TESTFLAGS)
	$(SLANGC) test zokor/internal/smtp $(TESTFLAGS)
	$(SLANGC) test zokor/internal/oauth $(TESTFLAGS)
	$(SLANGC) test examples/ports/src/domain/inventory $(TESTFLAGS)
	$(SLANGC) test examples/ports/src/application/inventory $(TESTFLAGS)
	$(SLANGC) test examples/ports/src/infrastructure/memory $(TESTFLAGS)
	$(SLANGC) test examples/ports/src/interfaces/web $(TESTFLAGS)

cli:
	mkdir -p bin
	$(SLANGC) cmd/zokor/main.sl -o bin/zokor

# cmd/zokor/templates.sl embeds cmd/zokor/templates/ for `zokor new` and
# `zokor add`; templates-check fails when someone edited a template and
# did not regenerate it.
templates:
	sh cmd/zokor/gen_templates.sh

templates-check:
	sh cmd/zokor/gen_templates.sh --check

cli-test: cli
	sh tests/cli.sh
	SLANGC="$(SLANGC)" sh tests/scaffold.sh

example:
	$(SLANGC) examples/hello/main.sl --run

example-ports:
	$(SLANGC) examples/ports/src/main.sl --run

example-chat:
	$(SLANGC) examples/chat/main.sl --run

# docs/ is not a package (`slangc test` cannot run it), so its line here
# is the guide's drift check: every ```slang block in llms-small.txt
# must still compile and run. www/check_content.sh does the same for the
# programs on the website.
snippets:
	SLANGC="$(SLANGC)" docs/check_snippets.sh
	SLANGC="$(SLANGC)" www/check_content.sh

# Records again the answers the homepage shows, from www/demo/main.sl.
demo:
	SLANGC="$(SLANGC)" www/check_content.sh --record

# docs/api.txt is generated from the doc comments in zokor/*.sl; api-check
# fails when someone changed a public symbol and did not regenerate it.
api:
	docs/gen_api.sh

api-check:
	docs/gen_api.sh --check

docs: api
	python3 www/build.py

docs-check: api-check
	python3 -B -m unittest www.test_build
	python3 www/build.py --check

# Everything CI runs.
check: test example example-chat example-ports snippets api-check docs-check templates-check cli-test
