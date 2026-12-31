# BusyBox: a shell (hush), an init system and basic tools. It is not in the default build, because it replaces
# wasibox, wash and coreutils:
#   make PACKAGES="busybox jswasi" JSWASI_INSTALL_SYSCALLS_TEST=0
PACKAGES_OPTIONAL += busybox

BUSYBOX_DEPENDENCIES := WASI_SDK WASI_POSIX
BUSYBOX_PKG_NAME := busybox

BUSYBOX_SRC_REV := 371fe9f71d445d18be28c82a2a6d82115c8af19d
BUSYBOX_SRC_URL := $(call github_url,mirror,busybox,$(BUSYBOX_SRC_REV))

# Configuration fragments from this directory or paths of your own ones, the last value of an option is used
BUSYBOX_CONFIGS ?= small medium init
# Links to busybox for all applets. Links of other packages, for instance coreutils, have priority.
BUSYBOX_INSTALL_SYMLINKS ?= 1
# Use BusyBox as the init system: install its files in /etc and the kernel configuration
BUSYBOX_INSTALL_INIT ?= 1

BUSYBOX_ROOTFS_PATH := /usr/bin/busybox
BUSYBOX_DIST := $(ROOTFS_DIR)$(BUSYBOX_ROOTFS_PATH)

$(eval $(call get-sources,BUSYBOX))

BUSYBOX_BUILD := $(BUSYBOX_SRC_DIR)/busybox.wasm
BUSYBOX_MOUNT_POINT := $(BUSYBOX_SRC_DIR)/mount_point.o
BUSYBOX_FRAGMENTS = $(foreach c,$(BUSYBOX_CONFIGS),$(if $(findstring /,$(c)),$(c),$(BUSYBOX_PKG_DIR)/$(c).config))

# BB_GLOBAL_CONST: see include/libbb.h in BusyBox
BUSYBOX_CC = $(WASI_SDK_CLANG) --target=$(WASI_TARGET) --config=$(WASI_POSIX_CONFIG) \
	-DBB_GLOBAL_CONST= -Wno-macro-redefined -Wno-ignored-optimization-argument

BUSYBOX_LDFLAGS := -Wl,--wrap=find_mount_point -Wl,-u,__main_argc_argv -Wl,--gc-sections -Wl,--strip-debug

# Changes only if BUSYBOX_CONFIGS is different than in the previous build
.PHONY: BUSYBOX_CONFIGS_CHECK
$(BUSYBOX_SRC_DIR)/.configs: BUSYBOX_CONFIGS_CHECK | $(BUSYBOX_SRC_DIR)
	echo "$(BUSYBOX_CONFIGS)" | cmp -s - $@ || echo "$(BUSYBOX_CONFIGS)" >$@

$(BUSYBOX_SRC_DIR)/.config: $(BUSYBOX_SRC_DIR)/.configs $(BUSYBOX_FRAGMENTS) $(BUSYBOX_PKG_DIR)/config.py | $(BUSYBOX_SRC_DIR)
	@echo "INFO: Configuring BUSYBOX..."
	$(MAKE) -C $(BUSYBOX_SRC_DIR) allnoconfig >/dev/null
	python3 $(BUSYBOX_PKG_DIR)/config.py $@ $(BUSYBOX_FRAGMENTS)
	(yes "" || true) | $(MAKE) -C $(BUSYBOX_SRC_DIR) oldconfig >/dev/null
	touch $@

$(BUSYBOX_MOUNT_POINT): $(BUSYBOX_PKG_DIR)/mount_point.c | $(BUSYBOX_SRC_DIR) $(BUSYBOX_DEPENDENCIES)
	$(BUSYBOX_CC) -Os -c $< -o $@

# The makefile of BusyBox can not link for WASI, so its last step always fails and the link is done here. If a source
# file does not compile, the link fails.
$(BUSYBOX_BUILD): $(BUSYBOX_SRC_DIR)/.config $(BUSYBOX_MOUNT_POINT) | $(BUSYBOX_DEPENDENCIES)
	@echo "INFO: Building BUSYBOX..."
	CLANG="$(WASI_SDK_CLANG)" $(MAKE) -k -j$(shell nproc) -C $(BUSYBOX_SRC_DIR) CC="$(BUSYBOX_CC)" \
		LD="bash $(BUSYBOX_PKG_DIR)/ld.sh" AR=$(WASI_SDK_AR) NM=$(WASI_SDK_PATH)/bin/llvm-nm \
		OBJCOPY=$(WASI_SDK_PATH)/bin/llvm-objcopy STRIP=true HOSTCC=gcc SKIP_STRIP=y busybox_unstripped \
		>$(BUSYBOX_SRC_DIR)/build.log 2>&1 || true
	! grep "error:" $(BUSYBOX_SRC_DIR)/build.log | grep -v -e "-group" -e "linker command"
	cd $(BUSYBOX_SRC_DIR) && \
	$(BUSYBOX_CC) $(BUSYBOX_LDFLAGS) -o $@ \
		$$(find . -name built-in.o -not -path './scripts/*') $$(find . -name lib.a) $(BUSYBOX_MOUNT_POINT)

.PHONY: BUSYBOX
BUSYBOX: $(BUSYBOX_BUILD) | $(ROOTFS_DIR) $(RESOURCES_DIR) $(if $(filter 1,$(BUSYBOX_INSTALL_INIT)),JSWASI)
	@echo "INFO: Installing BUSYBOX..."
	$(INSTALL) -D $(BUSYBOX_BUILD) $(BUSYBOX_DIST)
	if [ "$(BUSYBOX_INSTALL_SYMLINKS)" = "1" ]; then \
		for applet in $$(sed -n 's/^"\(.*\)" "\\0"$$/\1/p' $(BUSYBOX_SRC_DIR)/include/applet_tables.h); do \
			[ -L $(ROOTFS_DIR)/usr/bin/$$applet ] || [ -e $(ROOTFS_DIR)/usr/bin/$$applet ] || \
			ln -s $(BUSYBOX_ROOTFS_PATH) $(ROOTFS_DIR)/usr/bin/$$applet; \
		done; \
	fi
	if [ "$(BUSYBOX_INSTALL_INIT)" = "1" ]; then \
		cp -r $(BUSYBOX_PKG_DIR)/rootfs/* $(ROOTFS_DIR)/ && \
		mkdir -p $(ROOTFS_DIR)/root && \
		ln -sfn usr/bin $(ROOTFS_DIR)/bin && \
		ln -sfn usr/bin $(ROOTFS_DIR)/sbin && \
		cp $(BUSYBOX_PKG_DIR)/config.json $(RESOURCES_DIR)/config.json && \
		sed 's/"fsa"/"vfs"/' $(BUSYBOX_PKG_DIR)/config.json >$(RESOURCES_DIR)/vfs_config.json; \
	fi
