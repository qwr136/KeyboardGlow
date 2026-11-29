include ../KeyboardGlowBuild.mk
include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = KeyboardGlowPrefs
KeyboardGlowPrefs_FILES = $(wildcard *.m)
KeyboardGlowPrefs_CFLAGS = -fobjc-arc -I../Sources
ifneq ($(DEBUG),1)
KeyboardGlowPrefs_CFLAGS += -Oz
endif
KeyboardGlowPrefs_FRAMEWORKS = UIKit Foundation CoreFoundation
KeyboardGlowPrefs_PRIVATE_FRAMEWORKS = Preferences
KeyboardGlowPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
