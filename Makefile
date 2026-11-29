DEBUG = 0
FINALPACKAGE = 1

ARCHS = arm64 arm64e

# Share the SDK and deployment targets with the PreferenceBundle.
include KeyboardGlowBuild.mk
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = KeyboardGlow
KeyboardGlow_FILES = $(wildcard Hooks/*.xm Sources/*.m)
KeyboardGlow_CFLAGS = -fobjc-arc -I./Headers -I./Sources
ifneq ($(DEBUG),1)
KeyboardGlow_CFLAGS += -Oz
endif
KeyboardGlow_FRAMEWORKS = UIKit Foundation CoreFoundation QuartzCore
# Hook 库：roothide/theos 只提供 libsubstrate；roothide scheme 还要显式链 libroothide，
# 否则加载时报找不到符号。不写 ellekit：该工具链不带这个库。
ifneq ($(filter roothide,$(THEOS_PACKAGE_SCHEME)),)
KeyboardGlow_LIBRARIES = substrate roothide
else
KeyboardGlow_LIBRARIES = substrate
endif

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += KeyboardGlowPrefs
include $(THEOS_MAKE_PATH)/aggregate.mk

# Sandboxed keyboard hosts need to atomically read Settings' snapshot through
# jbroot(). Apply mode after Theos has rsynced layout into the package staging tree.
internal-stage::
	@if [ -d "$(THEOS_STAGING_DIR)/Library/KeyboardGlow" ]; then chmod 0777 "$(THEOS_STAGING_DIR)/Library/KeyboardGlow"; fi
