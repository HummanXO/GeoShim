TARGET = iphone:latest:15.0
ARCHS = arm64
include $(THEOS)/makefiles/common.mk
TOOL_NAME = cltest
cltest_FILES = main.m
cltest_CFLAGS = -fobjc-arc -Wall
cltest_FRAMEWORKS = Foundation CoreLocation
cltest_CODESIGN_FLAGS = -Sentitlements.plist
cltest_INSTALL_PATH = /usr/local/bin
include $(THEOS_MAKE_PATH)/tool.mk
