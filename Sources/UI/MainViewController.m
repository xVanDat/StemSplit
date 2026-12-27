#import "MainViewController.h"
#import "ModelManagerViewController.h"
#import "../Models/ModelManager.h"
#import "../Engines/StemSeparatorEngine.h"
#import "../Engines/ORTContext.h"
#import "../Engines/SpleeterEngine.h"
#import "../Engines/MDXNetEngine.h"
#import "../Audio/StemMixerPlayer.h"
#import <AVFoundation/AVFoundation.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface MainViewController () <UIDocumentPickerDelegate>
// Source file state
@property (nonatomic, strong, nullable) NSURL *selectedInputURL;
@property (nonatomic, strong) UILabel *fileNameLabel;
@property (nonatomic, strong) UILabel *fileInfoLabel;

// Engine & Separation UI
@property (nonatomic, strong) UISegmentedControl *engineSegment;
@property (nonatomic, strong) UISwitch *gpuSwitch;
@property (nonatomic, strong) UILabel *modelStatusLabel;
@property (nonatomic, strong) UIButton *separateButton;
@property (nonatomic, strong) UIProgressView *progressView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, assign) BOOL isSeparating;
@property (nonatomic, assign) volatile BOOL cancelSeparation;

// Mixer UI
@property (nonatomic, strong) UIView *mixerCard;
@property (nonatomic, strong) StemMixerPlayer *mixerPlayer;
@property (nonatomic, strong) UIButton *playPauseButton;
@property (nonatomic, strong) UISlider *seekSlider;
@property (nonatomic, strong) UILabel *currentTimeLabel;
@property (nonatomic, strong) UILabel *durationLabel;
@property (nonatomic, assign) BOOL isSeeking;
@property (nonatomic, strong, nullable) NSTimer *playbackTimer;

@property (nonatomic, strong) UISlider *vocalSlider;
@property (nonatomic, strong) UILabel *vocalPercentLabel;
@property (nonatomic, strong) UISlider *instSlider;
@property (nonatomic, strong) UILabel *instPercentLabel;
@property (nonatomic, strong) UIButton *exportButton;
@end

@implementation MainViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"StemSplit";
    self.view.backgroundColor = [UIColor colorWithRed:0.06 green:0.06 blue:0.09 alpha:1.0];

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithTitle:@"Models"
                                         style:UIBarButtonItemStylePlain
                                        target:self
                                        action:@selector(openModelManager)];

    self.mixerPlayer = [[StemMixerPlayer alloc] init];
    __weak typeof(self) weakSelf = self;
    self.mixerPlayer.onPlaybackEnded = ^{
        [weakSelf updatePlayButtonTitle];
        weakSelf.seekSlider.value = 0.0f;
        weakSelf.currentTimeLabel.text = @"00:00";
    };

    [self buildUI];
    [self refreshModelBadge];
    [self startPlaybackTimer];
}

- (void)dealloc {
    [self.playbackTimer invalidate];
    [self.mixerPlayer stop];
}

- (UIView *)makeCard {
    UIView *v = [[UIView alloc] init];
    v.backgroundColor = [UIColor colorWithRed:0.12 green:0.12 blue:0.16 alpha:1.0];
    v.layer.cornerRadius = 14.0;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    return v;
}

- (UIButton *)makeButton:(NSString *)title color:(UIColor *)color action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    btn.backgroundColor = color;
    btn.layer.cornerRadius = 10.0;
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [btn.heightAnchor constraintEqualToConstant:44.0].active = YES;
    return btn;
}

- (void)buildUI {
    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scroll];

    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 16.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scroll.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scroll.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scroll.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],

        [stack.topAnchor constraintEqualToAnchor:scroll.topAnchor constant:16.0],
        [stack.leadingAnchor constraintEqualToAnchor:scroll.leadingAnchor constant:16.0],
        [stack.trailingAnchor constraintEqualToAnchor:scroll.trailingAnchor constant:-16.0],
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-28.0],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-32.0]
    ]];

    // --- CARD 1: Audio Input ---
    UIView *inputCard = [self makeCard];
    [stack addArrangedSubview:inputCard];

    UILabel *inTitle = [[UILabel alloc] init];
    inTitle.text = @"1. Audio File";
    inTitle.textColor = [UIColor whiteColor];
    inTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];

    self.fileNameLabel = [[UILabel alloc] init];
    self.fileNameLabel.text = @"No audio selected";
    self.fileNameLabel.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    self.fileNameLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];
    self.fileNameLabel.numberOfLines = 2;

    self.fileInfoLabel = [[UILabel alloc] init];
    self.fileInfoLabel.text = @"Supports MP3, M4A, WAV, FLAC";
    self.fileInfoLabel.textColor = [UIColor colorWithWhite:0.55 alpha:1.0];
    self.fileInfoLabel.font = [UIFont systemFontOfSize:12];

    UIButton *pickBtn = [self makeButton:@"Choose Audio from Files"
                                   color:[UIColor colorWithRed:0.20 green:0.48 blue:0.95 alpha:1.0]
                                  action:@selector(pickAudioFile)];

    [self embedStack:@[inTitle, self.fileNameLabel, self.fileInfoLabel, pickBtn] inCard:inputCard];

    // --- CARD 2: Engine & Separation ---
    UIView *engineCard = [self makeCard];
    [stack addArrangedSubview:engineCard];

    UILabel *engTitle = [[UILabel alloc] init];
    engTitle.text = @"2. Separation Engine";
    engTitle.textColor = [UIColor whiteColor];
    engTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];

    self.engineSegment = [[UISegmentedControl alloc] initWithItems:@[@"Spleeter (Fast)", @"MDX-Net (Clean)"]];
    self.engineSegment.selectedSegmentIndex = 0;
    [self.engineSegment addTarget:self action:@selector(engineChanged) forControlEvents:UIControlEventValueChanged];

    UILabel *gpuLabel = [[UILabel alloc] init];
    gpuLabel.text = @"Metal GPU Acceleration (CoreML)";
    gpuLabel.textColor = [UIColor colorWithWhite:0.85 alpha:1.0];
    gpuLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightMedium];

    self.gpuSwitch = [[UISwitch alloc] init];
    self.gpuSwitch.on = [ORTContext sharedContext].useCoreMLGPU;
    self.gpuSwitch.onTintColor = [UIColor colorWithRed:0.20 green:0.70 blue:0.48 alpha:1.0];
    [self.gpuSwitch addTarget:self action:@selector(gpuSwitchChanged) forControlEvents:UIControlEventValueChanged];

    UIStackView *gpuRow = [[UIStackView alloc] initWithArrangedSubviews:@[gpuLabel, self.gpuSwitch]];
    gpuRow.axis = UILayoutConstraintAxisHorizontal;
    gpuRow.alignment = UIStackViewAlignmentCenter;
    gpuRow.distribution = UIStackViewDistributionEqualSpacing;

    self.modelStatusLabel = [[UILabel alloc] init];
    self.modelStatusLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    self.modelStatusLabel.numberOfLines = 0;
    self.modelStatusLabel.userInteractionEnabled = YES;
    [self.modelStatusLabel addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(openModelManager)]];

    self.separateButton = [self makeButton:@"Separate Vocal & Music"
                                     color:[UIColor colorWithRed:0.18 green:0.70 blue:0.45 alpha:1.0]
                                    action:@selector(separateButtonTapped)];

    self.progressView = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.progressView.progress = 0.0f;
    self.progressView.hidden = YES;
    self.progressView.progressTintColor = [UIColor colorWithRed:0.25 green:0.80 blue:0.55 alpha:1.0];

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.text = @"";
    self.statusLabel.textColor = [UIColor colorWithWhite:0.72 alpha:1.0];
    self.statusLabel.font = [UIFont systemFontOfSize:13];
    self.statusLabel.numberOfLines = 0;
    self.statusLabel.hidden = YES;

    [self embedStack:@[engTitle, self.engineSegment, gpuRow, self.modelStatusLabel, self.separateButton, self.progressView, self.statusLabel]
              inCard:engineCard];

    // --- CARD 3: Real-time Mixer & Export ---
    self.mixerCard = [self makeCard];
    self.mixerCard.alpha = 0.45;
    self.mixerCard.userInteractionEnabled = NO;
    [stack addArrangedSubview:self.mixerCard];

    UILabel *mixTitle = [[UILabel alloc] init];
    mixTitle.text = @"3. Stem Mixer (Real-time)";
    mixTitle.textColor = [UIColor whiteColor];
    mixTitle.font = [UIFont systemFontOfSize:16 weight:UIFontWeightBold];

    // Playback transport
    self.playPauseButton = [self makeButton:@"Play"
                                      color:[UIColor colorWithRed:0.25 green:0.55 blue:1.0 alpha:1.0]
                                     action:@selector(togglePlayPause)];

    self.seekSlider = [[UISlider alloc] init];
    self.seekSlider.minimumValue = 0.0f;
    self.seekSlider.maximumValue = 1.0f;
    self.seekSlider.value = 0.0f;
    [self.seekSlider addTarget:self action:@selector(seekBegan) forControlEvents:UIControlEventTouchDown];
    [self.seekSlider addTarget:self action:@selector(seekEnded) forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];

    self.currentTimeLabel = [[UILabel alloc] init];
    self.currentTimeLabel.text = @"00:00";
    self.currentTimeLabel.textColor = [UIColor colorWithWhite:0.70 alpha:1.0];
    self.currentTimeLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];

    self.durationLabel = [[UILabel alloc] init];
    self.durationLabel.text = @"00:00";
    self.durationLabel.textColor = [UIColor colorWithWhite:0.70 alpha:1.0];
    self.durationLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.durationLabel.textAlignment = NSTextAlignmentRight;

    UIStackView *timeRow = [[UIStackView alloc] initWithArrangedSubviews:@[self.currentTimeLabel, self.durationLabel]];
    timeRow.axis = UILayoutConstraintAxisHorizontal;
    timeRow.distribution = UIStackViewDistributionFillEqually;

    // Vocal slider row
    self.vocalPercentLabel = [[UILabel alloc] init];
    self.vocalPercentLabel.text = @"Vocal: 100%";
    self.vocalPercentLabel.textColor = [UIColor colorWithRed:1.0 green:0.55 blue:0.45 alpha:1.0];
    self.vocalPercentLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];

    self.vocalSlider = [[UISlider alloc] init];
    self.vocalSlider.minimumValue = 0.0f;
    self.vocalSlider.maximumValue = 100.0f;
    self.vocalSlider.value = 100.0f;
    self.vocalSlider.minimumTrackTintColor = [UIColor colorWithRed:1.0 green:0.45 blue:0.35 alpha:1.0];
    [self.vocalSlider addTarget:self action:@selector(vocalSliderChanged) forControlEvents:UIControlEventValueChanged];

    // Instrumental slider row
    self.instPercentLabel = [[UILabel alloc] init];
    self.instPercentLabel.text = @"Music (Instrumental): 100%";
    self.instPercentLabel.textColor = [UIColor colorWithRed:0.40 green:0.78 blue:1.0 alpha:1.0];
    self.instPercentLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];

    self.instSlider = [[UISlider alloc] init];
    self.instSlider.minimumValue = 0.0f;
    self.instSlider.maximumValue = 100.0f;
    self.instSlider.value = 100.0f;
    self.instSlider.minimumTrackTintColor = [UIColor colorWithRed:0.30 green:0.70 blue:1.0 alpha:1.0];
    [self.instSlider addTarget:self action:@selector(instSliderChanged) forControlEvents:UIControlEventValueChanged];

    // Presets row
    UIButton *pOrig = [self makePresetButton:@"Original" action:@selector(presetOriginal)];
    UIButton *pKara = [self makePresetButton:@"Karaoke (0/100)" action:@selector(presetKaraoke)];
    UIButton *pAcap = [self makePresetButton:@"Vocal Only" action:@selector(presetAcapella)];
    UIStackView *presetRow = [[UIStackView alloc] initWithArrangedSubviews:@[pOrig, pKara, pAcap]];
    presetRow.axis = UILayoutConstraintAxisHorizontal;
    presetRow.spacing = 8.0;
    presetRow.distribution = UIStackViewDistributionFillEqually;

    // Export button
    self.exportButton = [self makeButton:@"Export Mixed Audio (.m4a / .wav)"
                                   color:[UIColor colorWithRed:0.45 green:0.35 blue:0.92 alpha:1.0]
                                  action:@selector(exportMixTapped)];

    [self embedStack:@[
        mixTitle,
        self.playPauseButton,
        self.seekSlider,
        timeRow,
        self.vocalPercentLabel,
        self.vocalSlider,
        self.instPercentLabel,
        self.instSlider,
        presetRow,
        self.exportButton
    ] inCard:self.mixerCard];
}

- (UIButton *)makePresetButton:(NSString *)title action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightMedium];
    btn.backgroundColor = [UIColor colorWithWhite:0.20 alpha:1.0];
    btn.layer.cornerRadius = 8.0;
    [btn.heightAnchor constraintEqualToConstant:34.0].active = YES;
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    return btn;
}

- (void)embedStack:(NSArray<UIView *> *)views inCard:(UIView *)card {
    UIStackView *inner = [[UIStackView alloc] initWithArrangedSubviews:views];
    inner.axis = UILayoutConstraintAxisVertical;
    inner.spacing = 10.0;
    inner.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:inner];
    [NSLayoutConstraint activateConstraints:@[
        [inner.topAnchor constraintEqualToAnchor:card.topAnchor constant:16.0],
        [inner.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:16.0],
        [inner.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-16.0],
        [inner.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-16.0]
    ]];
}

#pragma mark - Navigation & Models

- (StemEngineType)selectedEngineType {
    return (self.engineSegment.selectedSegmentIndex == 0) ? StemEngineTypeSpleeter : StemEngineTypeMDXNet;
}

- (void)engineChanged {
    [self refreshModelBadge];
}

- (void)gpuSwitchChanged {
    [ORTContext sharedContext].useCoreMLGPU = self.gpuSwitch.isOn;
}

- (void)refreshModelBadge {
    StemEngineType type = [self selectedEngineType];
    BOOL ready = [[ModelManager sharedManager] isEngineInstalled:type];
    if (ready) {
        NSString *sz = [[ModelManager sharedManager] installedSizeStringForEngine:type];
        self.modelStatusLabel.text = [NSString stringWithFormat:@"Model ready (%@) — Offline", sz];
        self.modelStatusLabel.textColor = [UIColor colorWithRed:0.35 green:0.85 blue:0.55 alpha:1.0];
    } else {
        self.modelStatusLabel.text = @"Model not downloaded yet — Tap here or 'Models' to download";
        self.modelStatusLabel.textColor = [UIColor colorWithRed:0.98 green:0.65 blue:0.28 alpha:1.0];
    }
}

- (void)openModelManager {
    ModelManagerViewController *vc = [[ModelManagerViewController alloc] init];
    __weak typeof(self) weakSelf = self;
    vc.onModelsChanged = ^{
        [weakSelf refreshModelBadge];
    };
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:vc];
    [self presentViewController:nav animated:YES completion:nil];
}

#pragma mark - File Picker

- (void)pickAudioFile {
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeAudio]];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *src = urls.firstObject;
    if (!src) return;

    BOOL accessed = [src startAccessingSecurityScopedResource];
    NSString *ext = src.pathExtension.length > 0 ? src.pathExtension : @"m4a";
    NSURL *localCopy = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:[NSString stringWithFormat:@"stemsplit_source.%@", ext]]];
    [[NSFileManager defaultManager] removeItemAtURL:localCopy error:nil];

    NSError *copyErr = nil;
    BOOL ok = [[NSFileManager defaultManager] copyItemAtURL:src toURL:localCopy error:&copyErr];
    if (accessed) [src stopAccessingSecurityScopedResource];

    if (!ok) {
        [self showAlert:@"Import Error" message:copyErr.localizedDescription ?: @"Could not read audio file."];
        return;
    }

    self.selectedInputURL = localCopy;
    self.fileNameLabel.text = src.lastPathComponent;

    AVAudioFile *probe = [[AVAudioFile alloc] initForReading:localCopy error:nil];
    if (probe && probe.processingFormat.sampleRate > 0) {
        NSTimeInterval dur = (NSTimeInterval)probe.length / probe.processingFormat.sampleRate;
        self.fileInfoLabel.text = [NSString stringWithFormat:@"Duration: %@  •  %.0f Hz  •  %u ch",
                                   [self formatTime:dur],
                                   probe.processingFormat.sampleRate,
                                   (unsigned)probe.processingFormat.channelCount];
    } else {
        self.fileInfoLabel.text = @"Ready to separate";
    }
}

#pragma mark - Separation

- (void)separateButtonTapped {
    if (self.isSeparating) {
        self.cancelSeparation = YES;
        self.statusLabel.text = @"Cancelling...";
        return;
    }

    if (!self.selectedInputURL) {
        [self showAlert:@"No Audio File" message:@"Please choose an audio file first."];
        return;
    }

    StemEngineType engineType = [self selectedEngineType];
    ModelManager *mm = [ModelManager sharedManager];
    if (![mm isEngineInstalled:engineType]) {
        UIAlertController *ac = [UIAlertController alertControllerWithTitle:@"Model Not Downloaded"
                                                                    message:@"Download the selected AI model in the Models manager first."
                                                             preferredStyle:UIAlertControllerStyleAlert];
        [ac addAction:[UIAlertAction actionWithTitle:@"Open Models" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
            [self openModelManager];
        }]];
        [ac addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
        [self presentViewController:ac animated:YES completion:nil];
        return;
    }

    [self.mixerPlayer stop];
    [self updatePlayButtonTitle];

    id<StemSeparatorEngine> engine = nil;
    if (engineType == StemEngineTypeSpleeter) {
        engine = [[SpleeterEngine alloc] initWithVocalsModelPath:[mm spleeterVocalsPath]
                                          accompanimentModelPath:[mm spleeterAccompanimentPath]];
    } else {
        engine = [[MDXNetEngine alloc] initWithModelPath:[mm mdxNetModelPath]
                                modelOutputsInstrumental:YES];
    }

    NSURL *vocalOut = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"stemsplit_vocal.wav"]];
    NSURL *instOut  = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:@"stemsplit_inst.wav"]];

    self.isSeparating = YES;
    self.cancelSeparation = NO;
    self.engineSegment.enabled = NO;
    self.gpuSwitch.enabled = NO;
    self.progressView.hidden = NO;
    self.progressView.progress = 0.0f;
    self.statusLabel.hidden = NO;
    self.statusLabel.text = @"Starting...";
    [self.separateButton setTitle:@"Cancel Separation" forState:UIControlStateNormal];
    self.separateButton.backgroundColor = [UIColor colorWithRed:0.78 green:0.24 blue:0.26 alpha:1.0];

    NSDate *startTime = [NSDate date];
    NSURL *inputURL = self.selectedInputURL;

    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSError *err = nil;
        BOOL ok = [engine separateAudioAtURL:inputURL
                              outputVocalURL:vocalOut
                               outputInstURL:instOut
                                    progress:^(float progress, NSString *statusText) {
            dispatch_async(dispatch_get_main_queue(), ^{
                NSTimeInterval elapsed = [[NSDate date] timeIntervalSinceDate:startTime];
                self.progressView.progress = progress;
                NSString *fallback = [ORTContext sharedContext].lastFallbackReason;
                if (fallback.length > 0) {
                    NSString *shortReason = (fallback.length > 120) ? [fallback substringToIndex:120] : fallback;
                    self.statusLabel.text = [NSString stringWithFormat:@"%@ (%.0f%% • %.0fs)\nGPU fallback: %@",
                                             statusText, progress * 100.0f, elapsed, shortReason];
                } else {
                    self.statusLabel.text = [NSString stringWithFormat:@"%@ (%.0f%% • %.0fs)",
                                             statusText, progress * 100.0f, elapsed];
                }
            });
        } cancelFlag:&self->_cancelSeparation error:&err];

        dispatch_async(dispatch_get_main_queue(), ^{
            self.isSeparating = NO;
            self.engineSegment.enabled = YES;
            self.gpuSwitch.enabled = YES;
            [self.separateButton setTitle:@"Separate Vocal & Music" forState:UIControlStateNormal];
            self.separateButton.backgroundColor = [UIColor colorWithRed:0.18 green:0.70 blue:0.45 alpha:1.0];

            if (!ok) {
                self.statusLabel.text = err.localizedDescription ?: @"Separation failed.";
                if (err.code != -999) {
                    [self showAlert:@"Separation Failed" message:err.localizedDescription ?: @"Unknown error"];
                }
                return;
            }

            NSError *loadErr = nil;
            if ([self.mixerPlayer loadVocalURL:vocalOut instURL:instOut error:&loadErr]) {
                NSTimeInterval elapsed = [[NSDate date] timeIntervalSinceDate:startTime];
                NSString *backend = [ORTContext sharedContext].lastBackendName ?: @"CPU";
                self.statusLabel.text = [NSString stringWithFormat:@"Separated in %.1fs (%@) — Ready to mix!", elapsed, backend];
                self.mixerCard.alpha = 1.0;
                self.mixerCard.userInteractionEnabled = YES;
                self.durationLabel.text = [self formatTime:self.mixerPlayer.duration];
                self.currentTimeLabel.text = @"00:00";
                self.seekSlider.value = 0.0f;
                [self applyCurrentSlidersToPlayer];
            } else {
                [self showAlert:@"Audio Load Error" message:loadErr.localizedDescription ?: @"Failed to load stems."];
            }
        });
    });
}

#pragma mark - Mixer & Playback

- (void)startPlaybackTimer {
    self.playbackTimer = [NSTimer scheduledTimerWithTimeInterval:0.1
                                                          target:self
                                                        selector:@selector(tickPlaybackUI)
                                                        userInfo:nil
                                                         repeats:YES];
}

- (void)tickPlaybackUI {
    if (!self.mixerPlayer.isLoaded || self.isSeeking) return;
    NSTimeInterval dur = self.mixerPlayer.duration;
    NSTimeInterval cur = self.mixerPlayer.currentTime;
    if (dur > 0) {
        self.seekSlider.value = (float)(cur / dur);
    }
    self.currentTimeLabel.text = [self formatTime:cur];
}

- (void)togglePlayPause {
    if (!self.mixerPlayer.isLoaded) return;
    if (self.mixerPlayer.isPlaying) {
        [self.mixerPlayer pause];
    } else {
        [self.mixerPlayer play];
    }
    [self updatePlayButtonTitle];
}

- (void)updatePlayButtonTitle {
    [self.playPauseButton setTitle:(self.mixerPlayer.isPlaying ? @"Pause" : @"Play") forState:UIControlStateNormal];
}

- (void)seekBegan {
    self.isSeeking = YES;
}

- (void)seekEnded {
    self.isSeeking = NO;
    NSTimeInterval target = self.seekSlider.value * self.mixerPlayer.duration;
    [self.mixerPlayer seekToTime:target];
    self.currentTimeLabel.text = [self formatTime:target];
}

- (void)applyCurrentSlidersToPlayer {
    float v = self.vocalSlider.value / 100.0f;
    float i = self.instSlider.value / 100.0f;
    self.mixerPlayer.vocalVolume = v;
    self.mixerPlayer.instVolume = i;
    self.vocalPercentLabel.text = [NSString stringWithFormat:@"Vocal: %.0f%%", self.vocalSlider.value];
    self.instPercentLabel.text  = [NSString stringWithFormat:@"Music (Instrumental): %.0f%%", self.instSlider.value];
}

- (void)vocalSliderChanged { [self applyCurrentSlidersToPlayer]; }
- (void)instSliderChanged  { [self applyCurrentSlidersToPlayer]; }

- (void)presetOriginal {
    self.vocalSlider.value = 100.0f;
    self.instSlider.value = 100.0f;
    [self applyCurrentSlidersToPlayer];
}

- (void)presetKaraoke {
    self.vocalSlider.value = 0.0f;
    self.instSlider.value = 100.0f;
    [self applyCurrentSlidersToPlayer];
}

- (void)presetAcapella {
    self.vocalSlider.value = 100.0f;
    self.instSlider.value = 0.0f;
    [self applyCurrentSlidersToPlayer];
}

#pragma mark - Export

- (void)exportMixTapped {
    if (!self.mixerPlayer.isLoaded) return;

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Export Mixed Audio"
                                                                   message:[NSString stringWithFormat:@"Vocal %.0f%%  •  Music %.0f%%", self.vocalSlider.value, self.instSlider.value]
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Export M4A (AAC 256 kbps)" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self performExportWithFormat:StemExportFormatM4A];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Export WAV (Lossless 16-bit)" style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull action) {
        [self performExportWithFormat:StemExportFormatWAV];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];

    sheet.popoverPresentationController.sourceView = self.exportButton;
    sheet.popoverPresentationController.sourceRect = self.exportButton.bounds;
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)performExportWithFormat:(StemExportFormat)format {
    NSString *ext = (format == StemExportFormatM4A) ? @"m4a" : @"wav";
    NSString *baseName = [self.fileNameLabel.text stringByDeletingPathExtension];
    if (baseName.length == 0 || [baseName isEqualToString:@"No audio selected"]) baseName = @"StemSplit_Mix";
    NSString *outName = [NSString stringWithFormat:@"%@_V%.0f_M%.0f.%@", baseName, self.vocalSlider.value, self.instSlider.value, ext];
    NSURL *outURL = [NSURL fileURLWithPath:[NSTemporaryDirectory() stringByAppendingPathComponent:outName]];

    self.exportButton.enabled = NO;
    [self.exportButton setTitle:@"Exporting..." forState:UIControlStateNormal];

    [self.mixerPlayer exportMixToURL:outURL
                              format:format
                           vocalGain:(self.vocalSlider.value / 100.0f)
                            instGain:(self.instSlider.value / 100.0f)
                            progress:^(float progress) {
        [self.exportButton setTitle:[NSString stringWithFormat:@"Exporting %.0f%%...", progress * 100.0f]
                           forState:UIControlStateNormal];
    } completion:^(BOOL success, NSError * _Nullable error) {
        self.exportButton.enabled = YES;
        [self.exportButton setTitle:@"Export Mixed Audio (.m4a / .wav)" forState:UIControlStateNormal];
        if (!success) {
            [self showAlert:@"Export Failed" message:error.localizedDescription ?: @"Could not export file."];
            return;
        }
        UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[outURL] applicationActivities:nil];
        share.popoverPresentationController.sourceView = self.exportButton;
        share.popoverPresentationController.sourceRect = self.exportButton.bounds;
        [self presentViewController:share animated:YES completion:nil];
    }];
}

#pragma mark - Helpers

- (NSString *)formatTime:(NSTimeInterval)seconds {
    if (isnan(seconds) || seconds < 0) seconds = 0;
    int total = (int)seconds;
    return [NSString stringWithFormat:@"%02d:%02d", total / 60, total % 60];
}

- (void)showAlert:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
