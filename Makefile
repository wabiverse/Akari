.PHONY: install bundle dev test-ui test-showcases plugin apple_plugin plugin-zip apple_plugin-zip usdview run signer all dmg testflight universe format format-lint xcode

# Default target
all: bundle

# with submodule.recurse on in git's own settings, a package can't move to a version whose submodule has a commit that
# isn't here yet, so git leaves submodules to swiftpm in everything that make runs
export GIT_CONFIG_COUNT = 1
export GIT_CONFIG_KEY_0 = submodule.recurse
export GIT_CONFIG_VALUE_0 = false

# Configurable app name (override via command line: make bundle APP_NAME=MyApp)
APP_NAME ?= Kraken
# Device ID to build or run for (swift-bundler devices list)
PLATFORM ?=
# Device ID to build or run for (swift-bundler devices list)
DEVICE_ID ?=
CODESIGN_IDENTITY ?=
# a development profile for the device, made in the developer portal, else swift-bundler makes one through xcode
IOS_DEV_PROFILE ?=
# device builds claim the larger memory limit and address space, Kraken.entitlements, which the profile has to grant
DEVICE_SIGNING = $(if $(and $(CODESIGN_IDENTITY),$(filter iOS,$(PLATFORM))),--entitlements Kraken.entitlements $(if $(IOS_DEV_PROFILE),--provisioning-profile $(IOS_DEV_PROFILE)))
# Build configuration to use (override via command line: make bundle BUILD_CONFIG=debug)
BUILD_CONFIG ?= release
# USD scene for akari to render (override via command line: make run USD_SCENE=/path/to/scene.usd)
USD_SCENE ?=
# Whether to skip building entirely, and just run Akari (override via command line: make run SKIP_BUILD=1)
SKIP_BUILD ?=0

IS_SKIP_TRUE = $(filter-out 0,$(SKIP_BUILD))

# make universe picks where each dependency comes from, cloned into ../AkariUniverse, saved in universe.json
UNIVERSE = swift run -c release --quiet --package-path Tools/Universe universe
# a custom openusd from make universe builds from the usd_* packages it converted
UNIVERSE_PACKAGES = $(if $(wildcard universe.json),$(shell cat .build/universe/packages 2>/dev/null))
SOURCE_ENV = SWIFT_COLLECTIVE_DYNAMIC_LIBRARIES=1 WITH_APPLE_SWIFTUSD=0$(if $(UNIVERSE_PACKAGES), SWIFTUSD_PACKAGES=$(UNIVERSE_PACKAGES))
# swiftpm opens every openusd package at once, more files than the 256 a mac shell allows by default
OPEN_FILES = ulimit -Sn 10240 2>/dev/null || true;
# update takes the newest packages, make bundle PACKAGES=resolve keeps the ones Package.resolved names, like ci does
PACKAGES ?= update
# swift-bundler looks for every package in .build/checkouts, where swiftpm never puts one that swift package edit took to
# a folder of its own, so that folder is linked there
LINK_EDITED = for p in Packages/*; do c=".build/checkouts/$${p\#\#*/}"; [ ! -e "$$p" ] || [ -e "$$c" ] || ln -sfn "$$(cd "$$p" && pwd -P)" "$$c"; done
# runs swift package update, with the folders universe.json names in place of their packages
UPDATE_WITH = $(OPEN_FILES) $(if $(wildcard universe.json .build/universe/links.json),$(1) $(UNIVERSE) prepare && )$(1) swift package $(PACKAGES)$(if $(wildcard universe.json), && $(1) $(UNIVERSE) link) && $(LINK_EDITED)
UPDATE = $(call UPDATE_WITH,$(SOURCE_ENV))

install:
	@if command -v swift-bundler >/dev/null 2>&1 && swift-bundler --version 2>/dev/null | grep -q '^v[0-2]\.'; then \
		echo "swift-bundler $$(swift-bundler --version) is older than 3.0 and links without header padding, update it with: mint install moreSwift/swift-bundler@main"; \
		exit 1; \
	fi
	@if ! command -v swift-bundler >/dev/null 2>&1; then \
		echo "🍺 Installing mint via Homebrew..."; \
		brew install mint; \
		echo "🍺 Installing xcbeautify via Homebrew..."; \
		brew install xcbeautify; \
		echo "📦 Installing swift-bundler via Mint..."; \
		mint install moreSwift/swift-bundler@main; \
	else \
		echo "✅ swift-bundler is already available. Skipping installation."; \
	fi

# what swift-bundler compiles with, any other flags would compile everything again
BUNDLER_FLAGS = --arch $(shell uname -m) -Xlinker -headerpad_max_install_names -Xswiftc -DSWIFT_BUNDLER_METADATA -Xcc -DSWIFT_BUNDLER_METADATA

# builds the akari hydra plugin for an openusd built with the defaults of build_usd.py
# USD_ROOT checks it against the libraries of an openusd install
USD_ROOT ?=
PLUGIN_DIR ?= .build/plugin/Akari
PLUGIN_ENV = $(SOURCE_ENV) AKARI_PLUGIN=1

plugin: install
	@echo "📦 Building Akari Hydra Plugin..."
	$(call UPDATE_WITH,$(PLUGIN_ENV))
	$(OPEN_FILES) $(PLUGIN_ENV) swift build -c $(BUILD_CONFIG) --product Akari $(BUNDLER_FLAGS) -Xlinker -dead_strip_dylibs
	$(OPEN_FILES) Tools/Distribute/usd-plugin.sh "$$($(PLUGIN_ENV) swift build -c $(BUILD_CONFIG) --show-bin-path)" $(PLUGIN_DIR) "$(USD_ROOT)" "$(MAC_IDENTITY)"

# builds the plugin with apple/SwiftUsd, for an openusd built with --no-onetbb
apple_plugin apple_plugin-zip: PLUGIN_ENV = SWIFT_COLLECTIVE_DYNAMIC_LIBRARIES=1 WITH_APPLE_SWIFTUSD=1 AKARI_PLUGIN=1
apple_plugin apple_plugin-zip: PLUGIN_DIR = .build/apple_plugin/Akari
apple_plugin: plugin

# zips the plugin for a github release, NOTARIZE=1 also notarizes it with apple
PLUGIN_ZIP ?= $(DIST_DIR)/Akari-HydraPlugin-macOS-arm64.zip
NOTARIZE ?= 0

plugin-zip: plugin
	@if [ "$(NOTARIZE)" = "1" ]; then \
		Tools/Distribute/notarize-app.sh $(PLUGIN_DIR) $(PLUGIN_ZIP) $(NOTARY_PROFILE); \
	else \
		mkdir -p $(dir $(PLUGIN_ZIP)) && rm -f $(PLUGIN_ZIP) && ditto -c -k --norsrc --noextattr --keepParent $(PLUGIN_DIR) $(PLUGIN_ZIP); \
		echo "not notarized, a downloaded copy only loads after the user clears quarantine, NOTARIZE=1 to notarize"; \
		shasum -a 256 $(PLUGIN_ZIP); \
	fi

apple_plugin-zip: PLUGIN_ZIP = $(DIST_DIR)/Akari-HydraPlugin-no-onetbb-macOS-arm64.zip
apple_plugin-zip: plugin-zip

# swift-bundler copies every resource bundle it finds, so the ones only the other app uses go first
KRAKEN_RESOURCES = Akari_Kraken SwiftLabGeomVoxSplat_LabGeomVoxSplat
USDVIEW_RESOURCES = Akari_usdview MetaPySide_PySide MetaversePythonFramework_PyBundle swift-usd_UsdPython usd_hdEmbree_HdEmbree
WITHOUT = rm -rf $(foreach name,$(1),.build/out/Products/*/$(name).bundle)

# bundles usdview with python, qt, storm, embree and akari inside, akari as make plugin builds it
# NOTARIZE=1 also notarizes it with apple and zips it for download
# MAC_IDENTITY, NOTARY_PROFILE and USDVIEW_ID ship it under another developer account
USDVIEW_APP = .build/bundler/apps/usdview/usdview.app
USDVIEW_ZIP ?= $(DIST_DIR)/usdview-macOS-arm64.zip
USDVIEW_ID ?=

usdview: install
	@echo "📦 Bundling usdview..."
	$(UPDATE)
	@$(call WITHOUT,$(KRAKEN_RESOURCES))
	$(OPEN_FILES) $(PLUGIN_ENV) swift build -c $(BUILD_CONFIG) --product Akari $(BUNDLER_FLAGS)
	$(OPEN_FILES) $(SOURCE_ENV) swift-bundler bundle -c $(BUILD_CONFIG) usdview
	@find $(USDVIEW_APP)/Contents/Resources -type d \( -path '*/python/*/iOS' -o -path '*/python/*/xrOS' \) -prune -exec rm -rf {} +
	Tools/Distribute/sign-app.sh $(USDVIEW_APP) "$(MAC_IDENTITY)" $(USDVIEW_ID)
	@if [ "$(NOTARIZE)" = "1" ]; then \
		Tools/Distribute/notarize-app.sh $(USDVIEW_APP) $(USDVIEW_ZIP) $(NOTARY_PROFILE); \
	else \
		echo "not notarized, a downloaded copy is blocked the first time it opens, NOTARIZE=1 to notarize"; \
	fi

# openusd's libraries are libusd_*.dylib in kraken and in every openusd install, and dyld looks in DYLD_LIBRARY_PATH
# first, so a shell set up for an openusd build would load that build's openusd into kraken
# the hardened runtime makes dyld ignore DYLD_* variables, like the notarized release does
APP_BUNDLE = .build/bundler/apps/$(APP_NAME)/$(APP_NAME).app
IS_MAC_BUILD = $(if $(CODESIGN_IDENTITY),,$(if $(filter-out macOS,$(PLATFORM)),,mac))
HARDEN = codesign --force --sign - --options runtime --entitlements Tools/Distribute/hardened.entitlements $(APP_BUNDLE)

# libgodot comes universal, and its intel slice asks for a swift overlay that macs keep in the os, which swift-bundler
# looks for among the products since it reads every slice, so only the slice being built stays
# swiftpm names the artifacts folder after the checkout, so any name is looked in
GODOT_KITS = .build/artifacts/*/GodotLibrary/libgodot.xcframework/macos-arm64_x86_64/libgodotkit.dylib
THIN_GODOT = for kit in $(GODOT_KITS); do \
	if lipo -archs $$kit 2>/dev/null | grep -q ' '; then \
		lipo $$kit -thin $(shell uname -m) -output $$kit.thin && mv -f $$kit.thin $$kit || exit 1; fi; done

bundle: install
	@echo "📦 Bundling $(APP_NAME)..."
	$(UPDATE)
	@$(THIN_GODOT)
	@$(call WITHOUT,$(USDVIEW_RESOURCES))
	$(OPEN_FILES) $(SOURCE_ENV) swift-bundler bundle -c $(BUILD_CONFIG) $(if $(PLATFORM),-p $(PLATFORM)) $(if $(DEVICE_ID),--device $(DEVICE_ID)) $(if $(CODESIGN_IDENTITY),--identity $(CODESIGN_IDENTITY) --codesign) $(DEVICE_SIGNING) $(APP_NAME)
	$(if $(IS_MAC_BUILD),$(HARDEN))

# swift-bundler writes its metadata library again every run and links it into every product, which relinks every dylib
# a dev build passes its flags with the library left as it is, so only what changed builds, then swaps it into the bundle
DEV_METADATA = $(CURDIR)/.build/bundler/apps/$(APP_NAME)/metadata
DEV_BUILD = swift build -c $(BUILD_CONFIG) --product $(APP_NAME) --arch arm64 -Xlinker -headerpad_max_install_names --scratch-path $(CURDIR)/.build \
	-Xlinker -lmetadata -Xlinker -L$(DEV_METADATA) -Xswiftc -DSWIFT_BUNDLER_METADATA -Xcc -DSWIFT_BUNDLER_METADATA
DEV_PRODUCTS = .build/out/Products/$(if $(filter release,$(BUILD_CONFIG)),Release,Debug)

# rebuilds akari into the bundle make bundle made, script module sources included, new packages or other resources still need make bundle
dev: install
	@test -f $(DEV_METADATA)/libmetadata.a -a -d $(APP_BUNDLE) || { echo "make bundle once first"; exit 1; }
	@$(call WITHOUT,$(USDVIEW_RESOURCES))
	$(OPEN_FILES) $(SOURCE_ENV) $(DEV_BUILD)
	@# xcode bundles each library as a framework, which the binary built here never looks for, so those come in as dylibs
	@# a library from a package added since make bundle isn't there yet, so whatever the binary links comes in too
	@linked=$$(otool -L $(DEV_PRODUCTS)/$(APP_NAME) | sed -n 's/^[[:space:]]*@rpath\/\([^/ ]*\.dylib\) .*/\1/p'); \
	for lib in $(DEV_PRODUCTS)/*.dylib; do \
		into=$(APP_BUNDLE)/Contents/Libraries/$$(basename $$lib); \
		twin=$(APP_BUNDLE)/Contents/Frameworks/$$(basename $$lib .dylib | sed 's/^lib//').framework; \
		if { [ -f $$into ] && [ $$lib -nt $$into ]; } || { [ ! -f $$into ] && { [ -d $$twin ] || echo "$$linked" | grep -qx "$$(basename $$lib)"; }; }; then cp $$lib $$into.new && codesign --force --sign - $$into.new 2>/dev/null && mv -f $$into.new $$into && echo "updated $$(basename $$lib)"; fi; \
	done
	@# a running kraken keeps its mapped copy, so the new binary is written beside it and renamed over, never copied into it
	@# a copy that fails, like on a full disk, leaves the bundle's binary alone instead of renaming half a file over it
	@if [ $(DEV_PRODUCTS)/$(APP_NAME) -nt $(APP_BUNDLE)/Contents/MacOS/$(APP_NAME) ]; then \
		if cp $(DEV_PRODUCTS)/$(APP_NAME) $(APP_BUNDLE)/Contents/MacOS/$(APP_NAME).new; then \
			install_name_tool -add_rpath @executable_path/../Frameworks -add_rpath @executable_path/../Libraries \
				$(APP_BUNDLE)/Contents/MacOS/$(APP_NAME).new 2>/dev/null; \
			mv -f $(APP_BUNDLE)/Contents/MacOS/$(APP_NAME).new $(APP_BUNDLE)/Contents/MacOS/$(APP_NAME) && \
			echo "updated $(APP_NAME)"; \
		else \
			rm -f $(APP_BUNDLE)/Contents/MacOS/$(APP_NAME).new; exit 1; \
		fi; \
	fi
	@# scripts compile against the script module's sources in the bundle, so those follow the code like the binaries do
	@for kit in $$(find $(APP_BUNDLE)/Contents/Resources -type d -name ScriptKit -prune 2>/dev/null); do \
		if ! diff -rq Sources/Kraken/ScriptKit $$kit >/dev/null 2>&1; then \
			rsync -a --delete Sources/Kraken/ScriptKit/ $$kit/ && echo "updated ScriptKit"; \
		fi; \
	done
	@# the assets tab shows the bundle's own copy of the library, and rsync renames each new file over the old one, so a
	@# running kraken keeps reading the asset it opened
	@for library in $$(find $(APP_BUNDLE)/Contents/Resources -type d -name AssetLibrary -prune 2>/dev/null); do \
		if [ -n "$$(rsync -ai --delete --exclude .DS_Store Sources/Kraken/AssetLibrary/ $$library/)" ]; then \
			echo "updated AssetLibrary"; \
		fi; \
	done
	@# the preview skies and the studios sit beside the library
	@for library in $$(find $(APP_BUNDLE)/Contents/Resources -type d -name AssetLibrary -prune 2>/dev/null); do \
		for folder in Skydomes Studios; do \
			if [ -n "$$(rsync -ai --delete --exclude .DS_Store Sources/Kraken/$$folder/ $$(dirname $$library)/$$folder/)" ]; then \
				echo "updated $$folder"; \
			fi; \
		done; \
	done
	@# each package keeps its resources in a bundle of its own, like the splash artwork, and those follow the build too
	@for kit in $(APP_BUNDLE)/Contents/Resources/*.bundle; do \
		from=$(DEV_PRODUCTS)/$$(basename $$kit)/Contents/Resources; \
		into=$$kit/Contents/Resources/Contents/Resources; \
		if [ -d $$from ] && [ -d $$into ] && [ -n "$$(rsync -rci $$from/ $$into/)" ]; then \
			echo "updated $$(basename $$kit)"; \
		fi; \
	done
	$(HARDEN)

# clicks, drags and types in the kraken make dev or make bundle built, then checks what came of it
# make test-ui TEST=ClothTests runs one suite, and it works in windows of its own, so kraken can stay open meanwhile
# make test-ui TEST_FLAGS=--no-parallel works one window at a time, for a machine too small for several
TEST ?=
TEST_FLAGS ?=
test-ui:
	@test -d $(APP_BUNDLE) || { echo "make bundle once first"; exit 1; }
	cd Tests/KrakenUI && KRAKEN_APP=$(CURDIR)/$(APP_BUNDLE) swift test $(TEST_FLAGS) $(if $(TEST),--filter $(TEST))

# renders the showcases without a window and compares them with the last frames that were accepted on this machine
# make test-showcases SHOWCASES="Orca Caustic" renders only those
SHOWCASES ?=
test-showcases:
	@test -d $(APP_BUNDLE) || { echo "make bundle once first"; exit 1; }
	$(APP_BUNDLE)/Contents/MacOS/$(APP_NAME) -b -S Tools/Showcases/ShowcaseGrid.swift $(if $(SHOWCASES),-- $(SHOWCASES))

run: install
	@echo "▶️  Running $(APP_NAME)..."
	@$(call WITHOUT,$(USDVIEW_RESOURCES))
	@if [ "$(PLATFORM)" = "iOS" ]; then \
		$(UPDATE); \
		$(OPEN_FILES) $(SOURCE_ENV) swift-bundler run $(if $(IS_SKIP_TRUE),--skip-build) -c $(BUILD_CONFIG) $(if $(PLATFORM),-p $(PLATFORM)) $(if $(DEVICE_ID),--device $(DEVICE_ID)) $(if $(CODESIGN_IDENTITY),--identity $(CODESIGN_IDENTITY) --codesign) $(DEVICE_SIGNING) $(APP_NAME); \
	else \
		$(if $(IS_SKIP_TRUE),,$(UPDATE); $(OPEN_FILES) $(SOURCE_ENV) swift-bundler bundle -c $(BUILD_CONFIG) $(APP_NAME) || exit 1; $(HARDEN) || exit 1;) \
		$(APP_BUNDLE)/Contents/MacOS/$(APP_NAME) $(if $(USD_SCENE),--usd $(USD_SCENE)); \
	fi

# Distribution builds, the one time certificate and account setup is at the top of each script.
# a notarized dmg for macOS: make dmg
# a TestFlight upload for iOS: make testflight IOS_PROFILE=~/Downloads/Kraken_AppStore.mobileprovision
DIST_DIR ?= .build/dist
MAC_IDENTITY ?= Developer ID Application
NOTARY_PROFILE ?= kraken-notary
IOS_IDENTITY ?= Apple Distribution
IOS_PROFILE ?=
BUILD_NUMBER ?= $(shell date +%Y%m%d%H%M)

dmg: install
	$(UPDATE)
	@$(call WITHOUT,$(USDVIEW_RESOURCES))
	$(OPEN_FILES) $(SOURCE_ENV) swift-bundler bundle -c $(BUILD_CONFIG) $(APP_NAME)
	Tools/Distribute/macos-dmg.sh .build/bundler/apps/$(APP_NAME)/$(APP_NAME).app $(DIST_DIR) "$(MAC_IDENTITY)" $(NOTARY_PROFILE)

testflight: install
	@if [ -z "$(IOS_PROFILE)" ]; then echo "set IOS_PROFILE to the App Store provisioning profile, see Tools/Distribute/ios-testflight.sh"; exit 1; fi
	$(UPDATE)
	APP_NAME=$(APP_NAME) BUILD_CONFIG=$(BUILD_CONFIG) Tools/Distribute/ios-testflight.sh $(IOS_PROFILE) $(DIST_DIR) "$(IOS_IDENTITY)" $(BUILD_NUMBER)

universe:
	@$(UNIVERSE)

# xcode checks out packages with a PATH that skips homebrew, where a git-lfs filter set up globally fails, so the
# packages resolve from this shell first and xcode finds them checked out
XCODE_RESOLVE = xcodebuild -resolvePackageDependencies -skipMacroValidation -scheme $(APP_NAME) -scmProvider system -quiet

# readies the package for xcode, Kraken opens as the scheme on a release build, metal api validation off, match run destination
xcode: install
	@if git config --get filter.lfs.process >/dev/null && ! command -v git-lfs >/dev/null 2>&1; then \
		echo "git is set up for git-lfs but git-lfs isn't installed, install it with: brew install git-lfs"; \
		exit 1; \
	fi
	@echo "🛠️  Generating Xcode support..."
	$(UPDATE)
	$(OPEN_FILES) $(SOURCE_ENV) swift-bundler generate-xcode-support
	@swift Tools/xcode-support.swift $(APP_NAME)
	@# a new version of a package can fail on the first download of its submodule, and gets it on the second
	$(OPEN_FILES) $(SOURCE_ENV) $(XCODE_RESOLVE) || $(SOURCE_ENV) $(XCODE_RESOLVE)
	@open Package.swift -a /Applications/Xcode.app

# swiftformat plus one item per line, make format FILES="Sources/Kraken/KUI/KUI+PrimIcons.swift Sources/Kraken/KED"
FILES ?=
FORMAT = swift run -c release --quiet --package-path Tools/KrakenFormat kraken-format

format:
	@$(FORMAT) $(FILES)

# lists the files make format would change and leaves them alone
format-lint:
	@$(FORMAT) --lint $(FILES)

# The shader signer for hot reload, Tools/ShaderSign/.build/release/akari-sign once built
signer:
	swift build -c release --package-path Tools/ShaderSign
