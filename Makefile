# Theos Makefile — DLNACast for 大师兄影视 9.0.1
# Pure runtime swizzling: no CydiaSubstrate / ElleKit dependency.
# Build on a jailbroken iPhone with Theos installed (rootless or rootful).

# rootless (Dopamine / palera1n rootless / Serotonne...): keep the line below.
# rootful  (checkra1n / palera1n rootful): comment the line below out.
THEOS_PACKAGE_SCHEME := rootless

TARGET := iphone:clang:16.5:15.0
ARCHS  := arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = DLNACast
DLNACast_FILES = Tweak.m DLNADevice.m DLNAManager.m DLNAHTTPRelay.m DLNAHTTPClient.m DLNAPicker.m DLNALog.m
DLNACast_FRAMEWORKS = Foundation UIKit AVFoundation
DLNACast_CFLAGS = -fobjc-arc -Wno-unused-parameter -Wno-deprecated-declarations
# NOTE: no Substrate/ElleKit dependency — pure objc runtime swizzling.

# After installing the deb, restart the target app so the tweak takes effect.
INSTALL_TARGET_PROCESSES = Runner
after-install:: install.exec "killall -9 Runner || true"

include $(THEOS_MAKE_PATH)/tweak.mk
