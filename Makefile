PREFIX ?= $(HOME)/.local
BUILD_DIR ?= build

.PHONY: build install test clean

build:
	mkdir -p $(BUILD_DIR)
	swiftc -O -o $(BUILD_DIR)/agent-screen-capture src/capture.swift

install: build
	./install.sh

test:
	bash -n bin/agent-screen lib/live_worker.sh install.sh uninstall.sh
	python3 -m unittest discover -s tests -v

clean:
	rm -rf $(BUILD_DIR)

