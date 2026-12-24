SWIFT_SOURCES := $(wildcard Sources/ThreadStatus/*.swift)
FLAGS := -O -swift-version 6 -parse-as-library -module-cache-path .build/cache

# Some upgraded Command Line Tools installations have two identical SwiftBridging modules.
INCLUDE := $(dir $(shell xcrun --find swiftc))../include/swift
ifeq ($(shell grep -q "^module SwiftBridging " "$(INCLUDE)/module.modulemap" 2>/dev/null && grep -q "^module SwiftBridging " "$(INCLUDE)/bridging.modulemap" 2>/dev/null && echo duplicate),duplicate)
FLAGS += -vfsoverlay .build/overlay.json
OVERLAY := .build/overlay.json
endif

.PHONY: build test compare format lint
build: .build/t3code-thread-status

.build/t3code-thread-status: $(SWIFT_SOURCES) $(OVERLAY) Makefile
	@mkdir -p .build
	xcrun swiftc $(FLAGS) $(SWIFT_SOURCES) -o $@

.build/overlay.json: Makefile
	@mkdir -p .build
	@touch .build/empty.modulemap
	@printf '%s\n' '{"version":0,"overlay-relative":true,"roots":[{"type":"file","name":"$(abspath $(INCLUDE))/module.modulemap","external-contents":"empty.modulemap"}]}' > $@

test: build app .build/menu-tests
	.build/menu-tests
	node --test Tests/*.test.mjs

compare: build
	node Tests/compare.mjs

format:
	xcrun swift-format format --in-place --recursive Sources Tests

lint:
	xcrun swift-format lint --strict --recursive Sources Tests

COMMON := $(filter-out Sources/ThreadStatus/Probe.swift,$(SWIFT_SOURCES))
MENU := $(wildcard Sources/MenuBar/*.swift)
APP := .build/Thread\ Status\ for\ T3\ Code.app
BUNDLE := .build/Thread Status for T3 Code.app

.PHONY: app run
app: $(APP)/Contents/MacOS/T3CodeThreadStatus

$(APP)/Contents/MacOS/T3CodeThreadStatus: $(COMMON) $(MENU) Sources/MenuBar/Info.plist $(OVERLAY) Makefile
	@mkdir -p "$(BUNDLE)/Contents/MacOS"
	xcrun swiftc $(FLAGS) -target $(shell uname -m)-apple-macos14.0 $(COMMON) $(MENU) -o "$@"
	cp Sources/MenuBar/Info.plist "$(BUNDLE)/Contents/Info.plist"
	codesign --force --sign - "$(BUNDLE)"

run: app
	open "$(BUNDLE)"

MENU_TESTS := Sources/MenuBar/Presentation.swift Sources/MenuBar/Connection.swift Sources/MenuBar/Renewal.swift Tests/MenuTests.swift Tests/RenewalTests.swift

.build/menu-tests: $(COMMON) $(MENU_TESTS) $(OVERLAY) Makefile
	@mkdir -p .build
	xcrun swiftc $(FLAGS) $(COMMON) $(MENU_TESTS) -o $@
