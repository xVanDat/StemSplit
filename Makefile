TARGET := iphone:clang:latest:15.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = StemSplit

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = StemSplit

StemSplit_FILES = \
	Sources/main.m \
	Sources/AppDelegate.m \
	Sources/DSP/STFTProcessor.mm \
	Sources/Engines/ORTContext.mm \
	Sources/Engines/SpleeterEngine.mm \
	Sources/Engines/MDXNetEngine.mm \
	Sources/Models/ModelManager.m \
	Sources/Audio/AudioFileHelper.m \
	Sources/Audio/StemMixerPlayer.m \
	Sources/UI/MainViewController.m \
	Sources/UI/ModelManagerViewController.m

StemSplit_FRAMEWORKS = UIKit Foundation AVFoundation Accelerate CoreML UniformTypeIdentifiers AudioToolbox
StemSplit_CFLAGS = -fobjc-arc -O3 -IThirdParty/onnxruntime/include -ISources
StemSplit_CCFLAGS = -std=c++17 -fobjc-arc -O3 -IThirdParty/onnxruntime/include -ISources
ADDITIONAL_CFLAGS = -fno-modules
ADDITIONAL_OBJCFLAGS = -fno-modules
ADDITIONAL_OBJCCFLAGS = -fno-modules -fno-cxx-modules
StemSplit_LDFLAGS = -FThirdParty/onnxruntime/Frameworks -framework onnxruntime -Wl,-rpath,@executable_path/Frameworks -lc++ -ObjC
StemSplit_CODESIGN_FLAGS = -Sentitlements.plist

include $(THEOS_MAKE_PATH)/application.mk
