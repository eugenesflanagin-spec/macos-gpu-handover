# macos-gpu-handover is Copyright (C) 2026 by Eugene Flanagin. Licensed under BSD-3-Clause.
PREFIX  ?= /usr/local
DESTDIR ?=
BINDIR  ?= $(PREFIX)/bin
DOCDIR  ?= $(PREFIX)/share/doc/macos-gpu-handover

.PHONY: all check install uninstall
all:
	@echo "Nothing to build. 'make check' runs the tests, 'sudo make install' installs."

check:
	bash -n macos-gpu
	tests/run.sh

# existing settings are never overwritten; the arguments file can hold a key, so other users cannot read it
install:
	install -Dm755 macos-gpu "$(DESTDIR)$(BINDIR)/macos-gpu"
	install -d "$(DESTDIR)$(DOCDIR)" "$(DESTDIR)/etc"
	install -m644 README.md CHANGELOG.md CREDITS.md LICENSE examples/macos-gpu.conf examples/macos-gpu.args "$(DESTDIR)$(DOCDIR)/"
	[ -e "$(DESTDIR)/etc/macos-gpu.conf" ] || install -m644 examples/macos-gpu.conf "$(DESTDIR)/etc/macos-gpu.conf"
	[ -e "$(DESTDIR)/etc/macos-gpu.args" ] || install -m600 examples/macos-gpu.args "$(DESTDIR)/etc/macos-gpu.args"

uninstall:
	rm -f "$(DESTDIR)$(BINDIR)/macos-gpu"
	rm -rf "$(DESTDIR)$(DOCDIR)"
	@echo "Kept: /etc/macos-gpu.conf and /etc/macos-gpu.args"
