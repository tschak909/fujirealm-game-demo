# FujiRealm for the Atari 5200: a flat 32K FujiNet cartridge image.
#
# The game is atari8-client/fujirealm.asm, assembled with -d:A5200=1; src/
# holds the 5200 layer under it. Point it at your server once in config.mk:
#   cp config.mk.example config.mk

MADS ?= mads
SERVER_HOST ?= localhost
HYBRID_SERVER_PORT ?= 9000
LOGIN_SERVER_PORT ?= 9010
REMOTE_PLAYER_SLOTS ?= 12
PMG_PLAYER ?= 1

-include config.mk

# An empty SERVER_HOST (e.g. a parent make passing SERVER_HOST=) would bake a
# devicespec with no host; fall back to localhost instead.
ifeq ($(strip $(SERVER_HOST)),)
override SERVER_HOST := localhost
endif

TOOLS := ../tools
GAME := ../atari8-client
GEN := $(GAME)/generated
BUILD := build
A52 := fujirealm.a52
XEX := $(BUILD)/fujirealm5200.xex
LST := $(BUILD)/fujirealm5200.lst
LAB := $(BUILD)/fujirealm5200.lab
SRC := fujirealm5200.asm $(wildcard src/*.asm src/*.inc) $(GAME)/fujirealm.asm

.PHONY: all check clean endpoint FORCE

all: $(A52)

$(BUILD):
	mkdir -p $@

# The shared source includes atari8-client/generated/ (MADS looks next to the
# including file first), so the 5200 build regenerates those includes with
# its own settings, as the 800 build does on every run.
generated: FORCE
	$(MAKE) --no-print-directory -C $(GAME) generated/fujirealm_art.inc generated/fujirealm_pm_art.inc
	python3 $(TOOLS)/write_server_host_default.py "$(SERVER_HOST)" "$(HYBRID_SERVER_PORT)" "$(LOGIN_SERVER_PORT)" $(GEN)/server_host_default.inc
	python3 $(TOOLS)/write_remote_player_options.py "$(REMOTE_PLAYER_SLOTS)" $(GEN)/build_options.inc $(GEN)/remote_player_arrays.inc "$(PMG_PLAYER)"

$(A52): generated $(SRC) tools/mka52.py tools/checkrom.py | $(BUILD)
	$(MADS) fujirealm5200.asm -d:A5200=1 -s -l:$(LST) -t:$(LAB) -o:$(XEX)
	python3 tools/checkrom.py $(LST) $(LAB)
	python3 tools/mka52.py $(XEX) $(LAB) $@
	@$(MAKE) --no-print-directory endpoint

check: $(A52)

endpoint:
	@printf 'server: %s  realtime port %s  login port %s\n' \
		'$(SERVER_HOST)' '$(HYBRID_SERVER_PORT)' '$(LOGIN_SERVER_PORT)'

clean:
	rm -rf $(BUILD) $(A52)
