# GNU bash. It is not in the default build, because it needs tools from another package, for instance BusyBox:
#   make PACKAGES="bash busybox jswasi" JSWASI_INSTALL_SYSCALLS_TEST=0
PACKAGES_OPTIONAL += bash

BASH_DEPENDENCIES := WASI_SDK WASI_POSIX

BASH_SRC_VERSION := 5.2.21
BASH_SRC_URL ?= https://ftp.gnu.org/gnu/bash/bash-$(BASH_SRC_VERSION).tar.gz
BASH_SRC_TAR := $(BUILD_DIR)/bash-$(BASH_SRC_VERSION).tar.gz
BASH_SRC_DIR := $(BUILD_DIR)/bash-$(BASH_SRC_VERSION)
BASH_BUILD_DIR := $(BASH_SRC_DIR)/build
BASH_BUILD := $(BASH_BUILD_DIR)/bash

# Use bash as the login shell of the init system from the busybox package
BASH_LOGIN_SHELL ?= 0

BASH_ROOTFS_PATH := /usr/bin/bash
BASH_DIST := $(ROOTFS_DIR)$(BASH_ROOTFS_PATH)

BASH_CLEAN_CMDS := rm -rf $(BASH_SRC_TAR) $(BASH_SRC_DIR)

$(BASH_SRC_TAR): | $(BUILD_DIR)
	@echo "INFO: Downloading sources for BASH..."
	wget -qO $@ $(BASH_SRC_URL) || (rm -f $@; false)

$(BASH_SRC_DIR): $(BASH_SRC_TAR)
	@echo "INFO: Extracting sources for BASH..."
	mkdir -p $@
	tar --strip-components 1 -xf $< -C $@
	touch $@

$(eval $(call apply-patches,BASH))

BASH_CC = $(WASI_SDK_CLANG) --target=$(WASI_TARGET) --config=$(WASI_POSIX_CONFIG)

# NO_MAIN_ENV_ARG: main() has only two arguments in WASI
BASH_CFLAGS := -Os -w -Wno-implicit-function-declaration -DNO_MAIN_ENV_ARG

# readline and termcap define the same variables
BASH_LDFLAGS := -Wl,--allow-multiple-definition -Wl,--gc-sections -Wl,--strip-debug -lc-printscan-long-double

# Results of the checks that need to run a program, configure assumes the worst otherwise
BASH_CONFIGURE_CACHE := \
	ac_cv_func_mmap_fixed_mapped=no \
	bash_cv_dev_fd=standard \
	bash_cv_dev_stdin=present \
	bash_cv_func_sigsetjmp=missing \
	bash_cv_func_strtoimax=no \
	bash_cv_getcwd_malloc=yes \
	bash_cv_job_control_missing=present \
	bash_cv_printf_a_format=yes \
	bash_cv_strtold_broken=no \
	bash_cv_sys_named_pipes=present \
	bash_cv_wexitstatus_offset=8

$(BASH_BUILD_DIR)/Makefile: $(BASH_SRC_DIR)/.patched | $(BASH_DEPENDENCIES)
	@echo "INFO: Configuring BASH..."
	mkdir -p $(BASH_BUILD_DIR)
	cd $(BASH_BUILD_DIR) && \
	CC="$(BASH_CC)" CC_FOR_BUILD=gcc AR=$(WASI_SDK_AR) RANLIB=$(WASI_SDK_RANLIB) \
		CFLAGS="$(BASH_CFLAGS)" LDFLAGS="$(BASH_LDFLAGS)" \
		../configure --host=wasm32-unknown-wasi --disable-net-redirections --disable-nls --without-bash-malloc \
		$(BASH_CONFIGURE_CACHE) >configure.log

$(BASH_BUILD): $(BASH_BUILD_DIR)/Makefile
	@echo "INFO: Building BASH..."
	$(MAKE) -C $(BASH_BUILD_DIR) -j$(shell nproc) bash >$(BASH_BUILD_DIR)/build.log 2>&1 || \
		(tail -n 30 $(BASH_BUILD_DIR)/build.log; false)

.PHONY: BASH
BASH: $(BASH_BUILD) | $(ROOTFS_DIR) $(if $(filter 1,$(BASH_LOGIN_SHELL)),BUSYBOX)
	@echo "INFO: Installing BASH..."
	$(INSTALL) -D $(BASH_BUILD) $(BASH_DIST)
	if [ "$(BASH_LOGIN_SHELL)" = "1" ]; then \
		sed -i 's|respawn:-/bin/sh|respawn:-$(BASH_ROOTFS_PATH)|' $(ROOTFS_DIR)/etc/inittab && \
		sed -i 's|:/bin/sh$$|:$(BASH_ROOTFS_PATH)|' $(ROOTFS_DIR)/etc/passwd && \
		sed -i '/^export SHELL=/d; $$a export SHELL=$(BASH_ROOTFS_PATH)' $(ROOTFS_DIR)/etc/profile; \
	fi
