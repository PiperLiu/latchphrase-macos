SHELL := /bin/bash
APP_PATH ?= $(CURDIR)/dist/Latchphrase.app
export CLANG_MODULE_CACHE_PATH := $(CURDIR)/.build/cache
export SWIFTPM_MODULECACHE_OVERRIDE := $(CURDIR)/.build/cache
.PHONY: help build app run format lint test check validate probe probe-device-preflight probe-device hooks clean icons icon-preview

help:
	@echo 'Latchphrase: make format | lint | test | check | app | icons | icon-preview | probe | run | hooks'

build:
	./Scripts/swift.sh build

format:
	xcrun swift-format format --in-place --recursive Package.swift Sources Tests Scripts/build-icon.swift Scripts/preview-icons.swift

lint:
	xcrun swift-format lint --strict --recursive Package.swift Sources Tests Scripts/build-icon.swift Scripts/preview-icons.swift
	python3 Scripts/check-project.py
	python3 Scripts/check-localization.py

test:
	./Scripts/swift.sh test
	python3 -m unittest discover -s Tests/BuildToolsTests

check: lint test

validate: check app

app:
	./Scripts/build-app.sh

probe:
	"$(APP_PATH)/Contents/MacOS/Latchphrase" --sandbox-probe
	"$(APP_PATH)/Contents/MacOS/Latchphrase" --broker-probe
	"$(APP_PATH)/Contents/MacOS/Latchphrase" --storage-probe

probe-device-preflight:
	"$(APP_PATH)/Contents/MacOS/Latchphrase" --device-preflight

# Requires a provisioned build and an operator at this Mac. Never part of CI or unattended probes.
probe-device:
	"$(APP_PATH)/Contents/MacOS/Latchphrase" --device-unlock-probe

run: app
	open dist/Latchphrase.app

hooks:
	git config core.hooksPath .githooks

clean:
	swift package --scratch-path "$$(python3 Scripts/build-path.py)" clean

icons:
	./Scripts/build-icons.sh

icon-preview: icons
	xcrun swift Scripts/preview-icons.swift build/icons/compiled/AppIcon.icns build/icons/preview.png
