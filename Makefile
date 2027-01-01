# =============================================================================
# alchemy-template — Daisy-bootloader firmware for Hermetic Modular Alchemy Lab
#
# Standard Daisy workflow (libDaisy core Makefile underneath):
#   make libdaisy       — build lib/libDaisy once after cloning
#   make                — build firmware (BOARD=v2 by default)
#   make program-dfu    — flash over USB (module in DFU mode first; see README)
#   make program-live   — reboot the running module over USB and flash it
#   make clean          — remove the build tree
# =============================================================================

TARGET = stereo_eq

# Alchemy Lab board revision: v1 | v2
BOARD ?= v2
ifeq ($(filter $(BOARD),v1 v2),)
$(error BOARD must be 'v1' or 'v2' (got '$(BOARD)'))
endif

ALCHEMY_DIR  = lib/alchemy-sdk
LIBDAISY_DIR = lib/libDaisy

# ── App sources — yours to edit ─────────────────────────────────────────────
CPP_SOURCES = \
    src/stereo_eq.cpp \
    src/stereo_eq_dsp.cpp \
    src/stereo_eq_manual.cpp

# ── Alchemy SDK, compiled straight from the submodule ───────────────────────
CPP_SOURCES += $(sort $(shell find $(ALCHEMY_DIR)/framework/src -name '*.cpp'))
CPP_SOURCES += $(sort $(wildcard $(ALCHEMY_DIR)/hardware/alchemy-lab/$(BOARD)/src/*.cpp))

C_INCLUDES += \
    -Isrc \
    -I$(ALCHEMY_DIR)/framework/include \
    -I$(ALCHEMY_DIR)/hardware/include \
    -I$(ALCHEMY_DIR)/hardware/alchemy-lab/$(BOARD)/include

ifeq ($(BOARD),v2)
C_DEFS += -DALCHEMY_BOARD_V2
endif

# ── Version stamp (HostLink HELLO + descriptor) ─────────────────────────────
# version.txt is maintained by release-please; the short git hash marks
# exactly which commit a binary came from (+ "-dirty" for local changes).
FW_VERSION  := $(shell cat version.txt 2>/dev/null || echo 0.0.0)
FW_GIT_HASH := $(shell git describe --always --dirty --abbrev=7 --exclude '*' 2>/dev/null || echo dev)
C_DEFS += -DFW_VERSION='"$(FW_VERSION)"' -DFW_GIT_HASH='"$(FW_GIT_HASH)"'

# ── Daisy bootloader build (BOOT_SRAM) ──────────────────────────────────────
APP_TYPE = BOOT_SRAM
LDSCRIPT = $(ALCHEMY_DIR)/cmake/linkers/alchemy_stm32h750ib_sram.lds

# The Alchemy SDK requires C++17 (libDaisy's default is gnu++14).
CPP_STANDARD = -std=gnu++17

# ── libDaisy core Makefile does the rest ────────────────────────────────────
SYSTEM_FILES_DIR = $(LIBDAISY_DIR)/core
include $(SYSTEM_FILES_DIR)/Makefile

BOARD_STAMP := $(BUILD_DIR)/.board-$(BOARD)
ifeq ($(wildcard $(BOARD_STAMP)),)
_BOARD_GUARD := $(shell rm -f $(BUILD_DIR)/*.o $(BUILD_DIR)/*.d $(BUILD_DIR)/*.lst $(BUILD_DIR)/.board-* 2>/dev/null; mkdir -p $(BUILD_DIR); touch $(BOARD_STAMP))
endif

.PHONY: libdaisy
libdaisy:
	$(MAKE) -C $(LIBDAISY_DIR)

# Helper for CI / scripts to query evaluated Makefile variables (e.g. `make -s print-TARGET`).
print-%:
	@printf '%s\n' '$($*)'

# ── Flash without touching the module ───────────────────────────────────────
# HostLink reboots the running module into the system bootloader over the
# same USB connection the web editor uses, then dfu-util (-w waits for the
# DFU device to enumerate) writes the app.
USBPID ?= df11

.PHONY: program-live
program-live: all
	node $(ALCHEMY_DIR)/tools/hostlink-cli/hostlink.mjs reboot bootloader
	dfu-util -w -a 0 -s $(FLASH_ADDRESS):leave -D $(BUILD_DIR)/$(TARGET_BIN) -d ,0483:$(USBPID)
