SWIFTC ?= xcrun swiftc
PREFIX ?= $(HOME)/.local
export MACOSX_DEPLOYMENT_TARGET = 13.0
COMMON = -swift-version 5 -O -parse-as-library -module-cache-path .build/module-cache
SOURCES := $(wildcard Sources/*.swift)

.build/koi: $(SOURCES) Makefile
	@mkdir -p .build
	$(SWIFTC) -target $(shell uname -m)-apple-macosx$(MACOSX_DEPLOYMENT_TARGET) $(COMMON) $(SOURCES) -o $@

# One binary for Apple Silicon and Intel Macs, packaged as the installer expects.
.PHONY: dist install uninstall
dist: $(SOURCES) Makefile
	@mkdir -p .build/universal
	$(SWIFTC) -target arm64-apple-macosx$(MACOSX_DEPLOYMENT_TARGET) $(COMMON) $(SOURCES) -o .build/universal/koi-arm64
	$(SWIFTC) -target x86_64-apple-macosx$(MACOSX_DEPLOYMENT_TARGET) $(COMMON) $(SOURCES) -o .build/universal/koi-x86_64
	lipo -create .build/universal/koi-arm64 .build/universal/koi-x86_64 -output .build/universal/koi
	codesign --force --sign - .build/universal/koi
	@rm -rf dist && mkdir -p dist/koi/bin && cp .build/universal/koi dist/koi/bin/
	tar -czf dist/koi-macos.tar.gz -C dist koi
	@shasum -a 256 dist/koi-macos.tar.gz

install: .build/koi
	mkdir -p "$(PREFIX)/bin"
	cp .build/koi "$(PREFIX)/bin/koi"
	@echo "Installed: $(PREFIX)/bin/koi"

uninstall:
	rm -f "$(PREFIX)/bin/koi"
