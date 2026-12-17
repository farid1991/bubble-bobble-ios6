DEBUG = 0
ARCHS ?= armv7 armv7s
SDK_VERSION ?= 6.1
DEPLOY_TARGET ?= 6.0
TARGET = iphone:clang:$(SDK_VERSION):$(DEPLOY_TARGET)

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = BubbleBobble
BubbleBobble_INSTALL_PATH = /Applications
BubbleBobble_CODESIGN_FLAGS = -S

BB_IOS_USE_GLES ?= 1

BubbleBobble_FILES = \
	src/ios/main.m \
	src/ios/BBAppDelegate.m \
	src/ios/BBGameViewController.m \
	src/ios/BBTouchControlsView.m \
	src/ios/BBAudioQueueEngine.m \
	runtime/core/src/bb_static_core.c \
	src/common/bb_hash.c \
	src/common/bb_rom.c \
	src/mapper/bb_mmc1.c \
	src/mods/bb_mods.c \
	src/mods/bb_music_box.c \
	src/mods/bb_sound_catalog.c \
	src/mods/bb_audio_replacement.c \
	src/player/bb_runtime.c \
	src/player/bb_renderer.c \
	src/player/bb_snapshot.c \
	src/player/bb_apu.c \
	src/player/bb_wav.c \
	src/player/bb_audio_queue.c \
	src/player/bb_ppu_checkpoint.c \
	generated/semantics/bb_generated_semantics.c \
	generated/semantics/bb_generated_semantics_compact.c \
	generated/semantics/bb_generated_semantics_bank00.c \
	generated/semantics/bb_generated_semantics_bank01.c \
	generated/semantics/bb_generated_semantics_bank02.c \
	generated/semantics/bb_generated_semantics_bank03.c \
	generated/semantics/bb_generated_semantics_bank04.c \
	generated/semantics/bb_generated_semantics_bank05.c \
	generated/semantics/bb_generated_semantics_bank06.c \
	generated/semantics/bb_generated_semantics_bank07.c

BubbleBobble_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore OpenGLES AudioToolbox AVFoundation
BubbleBobble_LIBRARIES = pthread

BubbleBobble_CFLAGS = \
	-std=c11 \
	-O3 \
	-DBB_IOS_USE_GLES=$(BB_IOS_USE_GLES) \
	-Iruntime/core/include \
	-Isrc/common \
	-Isrc/mapper \
	-Isrc/static \
	-Isrc/player \
	-Isrc/mods \
	-Igenerated/structural \
	-Igenerated/direct_c \
	-Igenerated/semantics \
	-Wno-unused-function \
	-Wno-missing-braces

BubbleBobble_OBJCFLAGS = \
	-fobjc-arc \
	-O3 \
	-DBB_IOS_USE_GLES=$(BB_IOS_USE_GLES) \
	-Iruntime/core/include \
	-Isrc/ios

include $(THEOS_MAKE_PATH)/application.mk
