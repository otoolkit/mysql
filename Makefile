# mysqltoolbox 的构建入口。不依赖 make 也能跑：bash tests/run.sh

SHELL := /bin/bash

# 工程自带的 shellkit 副本。工程可能被 vendor 到别的机器上，
# 那时 PATH 上不一定有 shellkit —— 有自带副本就用它。
VENDOR_DIR := vendor/shellkit
VENDOR_CLI := $(VENDOR_DIR)/shellkit

.PHONY: help test lint fmt upgrade completion version vendor

help:
	@printf '%s\n' \
	  'make test        run all tests' \
	  'make lint        shellcheck static analysis' \
	  'make fmt         shfmt format check (check only)' \
	  'make upgrade     upgrade the project to the current template' \
	  'make completion  print the bash completion script' \
	  'make version     print the library version used by the project' \
	  'make vendor      mirror the library into vendor/shellkit'

test:
	@bash tests/run.sh

lint:
	@if command -v shellcheck >/dev/null 2>&1; then \
	  shellcheck -S warning -x bin/mysqltoolbox lib/*.sh commands/*.sh ext/*.sh tests/*.sh; \
	  else echo "shellcheck not installed, skipping"; fi

fmt:
	@if command -v shfmt >/dev/null 2>&1; then \
	  shfmt -d -i 2 -ci bin/mysqltoolbox lib/*.sh commands/*.sh ext/*.sh tests/*.sh; \
	  else echo "shfmt not installed, skipping"; fi

upgrade:
	@if [ -f "$(VENDOR_CLI)" ]; then \
	  bash "$(VENDOR_CLI)" upgrade "$(CURDIR)"; \
	elif command -v shellkit >/dev/null 2>&1; then \
	  shellkit upgrade "$(CURDIR)"; \
	else \
	  printf '%s\n' "shellkit not found: install one first (shellkit install-self), or keep vendor/shellkit/shellkit in this project" >&2; \
	  exit 3; \
	fi

vendor:
	@if [ -f "$(VENDOR_CLI)" ]; then \
	  bash "$(VENDOR_CLI)" vendor "$(CURDIR)"; \
	elif command -v shellkit >/dev/null 2>&1; then \
	  shellkit vendor "$(CURDIR)"; \
	else \
	  printf '%s\n' "shellkit not found: install one first (shellkit install-self), or keep vendor/shellkit/shellkit in this project" >&2; \
	  exit 3; \
	fi

completion:
	@bash bin/mysqltoolbox --completion bash

version:
	@bash bin/mysqltoolbox --version
