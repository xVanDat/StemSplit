#import "ModelManagerViewController.h"
#import "../Models/ModelManager.h"
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

@interface ModelManagerViewController () <UIDocumentPickerDelegate>
@property (nonatomic, strong) UILabel *spleeterStatusLabel;
@property (nonatomic, strong) UIProgressView *spleeterProgress;
@property (nonatomic, strong) UIButton *spleeterActionBtn;
@property (nonatomic, strong) UIButton *spleeterDeleteBtn;
@property (nonatomic, assign) BOOL spleeterDownloading;

@property (nonatomic, strong) UILabel *mdxStatusLabel;
@property (nonatomic, strong) UIProgressView *mdxProgress;
@property (nonatomic, strong) UIButton *mdxActionBtn;
@property (nonatomic, strong) UIButton *mdxDeleteBtn;
@property (nonatomic, assign) BOOL mdxDownloading;
@end

@implementation ModelManagerViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"AI Models";
    self.view.backgroundColor = [UIColor colorWithRed:0.06 green:0.06 blue:0.09 alpha:1.0];

    self.navigationItem.rightBarButtonItem =
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone
                                                      target:self
                                                      action:@selector(dismissSelf)];

    [self buildUI];
    [self refreshState];
}

- (void)dismissSelf {
    if (self.onModelsChanged) self.onModelsChanged();
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (UIView *)makeCard {
    UIView *v = [[UIView alloc] init];
    v.backgroundColor = [UIColor colorWithRed:0.12 green:0.12 blue:0.16 alpha:1.0];
    v.layer.cornerRadius = 14.0;
    v.translatesAutoresizingMaskIntoConstraints = NO;
    return v;
}

- (UIButton *)makeButtonWithTitle:(NSString *)title color:(UIColor *)color action:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeSystem];
    [btn setTitle:title forState:UIControlStateNormal];
    [btn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    btn.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    btn.backgroundColor = color;
    btn.layer.cornerRadius = 10.0;
    btn.translatesAutoresizingMaskIntoConstraints = NO;
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [btn.heightAnchor constraintEqualToConstant:42.0].active = YES;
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
        [stack.bottomAnchor constraintEqualToAnchor:scroll.bottomAnchor constant:-24.0],
        [stack.widthAnchor constraintEqualToAnchor:scroll.widthAnchor constant:-32.0]
    ]];

    UILabel *hint = [[UILabel alloc] init];
    hint.text = @"Download models once to run 100% offline on-device. You can delete them anytime to free storage.";
    hint.textColor = [UIColor colorWithWhite:0.70 alpha:1.0];
    hint.font = [UIFont systemFontOfSize:13];
    hint.numberOfLines = 0;
    [stack addArrangedSubview:hint];

    // Spleeter Card
    UIView *spCard = [self makeCard];
    [stack addArrangedSubview:spCard];
    self.spleeterStatusLabel = [[UILabel alloc] init];
    self.spleeterProgress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.spleeterActionBtn = [self makeButtonWithTitle:@"Download Spleeter"
                                                 color:[UIColor colorWithRed:0.20 green:0.50 blue:0.95 alpha:1.0]
                                                action:@selector(toggleSpleeterDownload)];
    self.spleeterDeleteBtn = [self makeButtonWithTitle:@"Delete"
                                                 color:[UIColor colorWithRed:0.75 green:0.22 blue:0.25 alpha:1.0]
                                                action:@selector(deleteSpleeter)];
    [self populateCard:spCard
                 title:@"Spleeter 2-Stems (Fast)"
              subtitle:@"Lightweight U-Net (~75 MB). Recommended for iPhone 7 Plus (~25-45s per song)."
           statusLabel:self.spleeterStatusLabel
              progress:self.spleeterProgress
             actionBtn:self.spleeterActionBtn
             deleteBtn:self.spleeterDeleteBtn
              extraBtn:nil];

    // MDX-Net Card
    UIView *mdxCard = [self makeCard];
    [stack addArrangedSubview:mdxCard];
    self.mdxStatusLabel = [[UILabel alloc] init];
    self.mdxProgress = [[UIProgressView alloc] initWithProgressViewStyle:UIProgressViewStyleDefault];
    self.mdxActionBtn = [self makeButtonWithTitle:@"Download MDX-Net"
                                            color:[UIColor colorWithRed:0.45 green:0.32 blue:0.92 alpha:1.0]
                                           action:@selector(toggleMDXDownload)];
    self.mdxDeleteBtn = [self makeButtonWithTitle:@"Delete"
                                            color:[UIColor colorWithRed:0.75 green:0.22 blue:0.25 alpha:1.0]
                                           action:@selector(deleteMDX)];
    UIButton *importBtn = [self makeButtonWithTitle:@"Import Custom .onnx from Files"
                                              color:[UIColor colorWithWhite:0.22 alpha:1.0]
                                             action:@selector(importCustomMDX)];
    [self populateCard:mdxCard
                 title:@"UVR-MDX-NET Inst HQ 3 (Clean)"
              subtitle:@"High-quality vocal/instrumental separation (~50 MB). Cleaner results (~1.5-2.5m on iPhone 7 Plus)."
           statusLabel:self.mdxStatusLabel
              progress:self.mdxProgress
             actionBtn:self.mdxActionBtn
             deleteBtn:self.mdxDeleteBtn
              extraBtn:importBtn];
}

- (void)populateCard:(UIView *)card
               title:(NSString *)title
            subtitle:(NSString *)subtitle
         statusLabel:(UILabel *)statusLabel
            progress:(UIProgressView *)progress
           actionBtn:(UIButton *)actionBtn
           deleteBtn:(UIButton *)deleteBtn
            extraBtn:(nullable UIButton *)extraBtn {
    UILabel *tLbl = [[UILabel alloc] init];
    tLbl.text = title;
    tLbl.textColor = [UIColor whiteColor];
    tLbl.font = [UIFont systemFontOfSize:17 weight:UIFontWeightBold];

    UILabel *sLbl = [[UILabel alloc] init];
    sLbl.text = subtitle;
    sLbl.textColor = [UIColor colorWithWhite:0.68 alpha:1.0];
    sLbl.font = [UIFont systemFontOfSize:13];
    sLbl.numberOfLines = 0;

    statusLabel.textColor = [UIColor colorWithRed:0.45 green:0.85 blue:0.60 alpha:1.0];
    statusLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    statusLabel.numberOfLines = 0;

    progress.hidden = YES;
    progress.progressTintColor = [UIColor colorWithRed:0.35 green:0.65 blue:1.0 alpha:1.0];

    UIStackView *btnRow = [[UIStackView alloc] initWithArrangedSubviews:@[actionBtn, deleteBtn]];
    btnRow.axis = UILayoutConstraintAxisHorizontal;
    btnRow.spacing = 10.0;
    [deleteBtn.widthAnchor constraintEqualToConstant:88.0].active = YES;

    NSMutableArray *items = [@[tLbl, sLbl, statusLabel, progress, btnRow] mutableCopy];
    if (extraBtn) [items addObject:extraBtn];

    UIStackView *inner = [[UIStackView alloc] initWithArrangedSubviews:items];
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

- (void)refreshState {
    ModelManager *mm = [ModelManager sharedManager];

    BOOL spOK = [mm isSpleeterInstalled];
    if (!self.spleeterDownloading) {
        self.spleeterStatusLabel.text = spOK
            ? [NSString stringWithFormat:@"Installed (%@)", [mm installedSizeStringForEngine:StemEngineTypeSpleeter]]
            : @"Not downloaded";
        self.spleeterStatusLabel.textColor = spOK
            ? [UIColor colorWithRed:0.35 green:0.85 blue:0.55 alpha:1.0]
            : [UIColor colorWithRed:0.95 green:0.65 blue:0.30 alpha:1.0];
        [self.spleeterActionBtn setTitle:(spOK ? @"Re-download" : @"Download Spleeter") forState:UIControlStateNormal];
        self.spleeterDeleteBtn.hidden = !spOK;
        self.spleeterProgress.hidden = YES;
    }

    BOOL mdxOK = [mm isMDXNetInstalled];
    if (!self.mdxDownloading) {
        self.mdxStatusLabel.text = mdxOK
            ? [NSString stringWithFormat:@"Installed (%@)", [mm installedSizeStringForEngine:StemEngineTypeMDXNet]]
            : @"Not downloaded";
        self.mdxStatusLabel.textColor = mdxOK
            ? [UIColor colorWithRed:0.35 green:0.85 blue:0.55 alpha:1.0]
            : [UIColor colorWithRed:0.95 green:0.65 blue:0.30 alpha:1.0];
        [self.mdxActionBtn setTitle:(mdxOK ? @"Re-download" : @"Download MDX-Net") forState:UIControlStateNormal];
        self.mdxDeleteBtn.hidden = !mdxOK;
        self.mdxProgress.hidden = YES;
    }
}

- (void)toggleSpleeterDownload {
    ModelManager *mm = [ModelManager sharedManager];
    if (self.spleeterDownloading) {
        [mm cancelDownloadForEngine:StemEngineTypeSpleeter];
        self.spleeterDownloading = NO;
        [self refreshState];
        return;
    }

    self.spleeterDownloading = YES;
    self.spleeterProgress.hidden = NO;
    self.spleeterProgress.progress = 0.0f;
    self.spleeterDeleteBtn.hidden = YES;
    [self.spleeterActionBtn setTitle:@"Cancel" forState:UIControlStateNormal];

    __weak typeof(self) weakSelf = self;
    [mm downloadEngine:StemEngineTypeSpleeter progress:^(float progress, NSString *statusText) {
        weakSelf.spleeterProgress.progress = progress;
        weakSelf.spleeterStatusLabel.text = statusText;
        weakSelf.spleeterStatusLabel.textColor = [UIColor colorWithRed:0.45 green:0.75 blue:1.0 alpha:1.0];
    } completion:^(BOOL success, NSError * _Nullable error) {
        weakSelf.spleeterDownloading = NO;
        [weakSelf refreshState];
        if (!success && error && error.code != NSURLErrorCancelled) {
            [weakSelf showAlert:@"Download Failed" message:error.localizedDescription];
        } else if (success && weakSelf.onModelsChanged) {
            weakSelf.onModelsChanged();
        }
    }];
}

- (void)deleteSpleeter {
    [[ModelManager sharedManager] deleteEngineModels:StemEngineTypeSpleeter error:nil];
    [self refreshState];
    if (self.onModelsChanged) self.onModelsChanged();
}

- (void)toggleMDXDownload {
    ModelManager *mm = [ModelManager sharedManager];
    if (self.mdxDownloading) {
        [mm cancelDownloadForEngine:StemEngineTypeMDXNet];
        self.mdxDownloading = NO;
        [self refreshState];
        return;
    }

    self.mdxDownloading = YES;
    self.mdxProgress.hidden = NO;
    self.mdxProgress.progress = 0.0f;
    self.mdxDeleteBtn.hidden = YES;
    [self.mdxActionBtn setTitle:@"Cancel" forState:UIControlStateNormal];

    __weak typeof(self) weakSelf = self;
    [mm downloadEngine:StemEngineTypeMDXNet progress:^(float progress, NSString *statusText) {
        weakSelf.mdxProgress.progress = progress;
        weakSelf.mdxStatusLabel.text = statusText;
        weakSelf.mdxStatusLabel.textColor = [UIColor colorWithRed:0.45 green:0.75 blue:1.0 alpha:1.0];
    } completion:^(BOOL success, NSError * _Nullable error) {
        weakSelf.mdxDownloading = NO;
        [weakSelf refreshState];
        if (!success && error && error.code != NSURLErrorCancelled) {
            [weakSelf showAlert:@"Download Failed" message:error.localizedDescription];
        } else if (success && weakSelf.onModelsChanged) {
            weakSelf.onModelsChanged();
        }
    }];
}

- (void)deleteMDX {
    [[ModelManager sharedManager] deleteEngineModels:StemEngineTypeMDXNet error:nil];
    [self refreshState];
    if (self.onModelsChanged) self.onModelsChanged();
}

- (void)importCustomMDX {
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeData, UTTypeItem]];
    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) return;
    NSError *err = nil;
    if ([[ModelManager sharedManager] importCustomMDXModelFromURL:url error:&err]) {
        [self refreshState];
        if (self.onModelsChanged) self.onModelsChanged();
        [self showAlert:@"Imported" message:@"Custom MDX-Net .onnx model imported successfully."];
    } else {
        [self showAlert:@"Import Failed" message:err.localizedDescription ?: @"Could not copy file."];
    }
}

- (void)showAlert:(NSString *)title message:(NSString *)message {
    UIAlertController *ac = [UIAlertController alertControllerWithTitle:title
                                                                message:message
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ac addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:ac animated:YES completion:nil];
}

@end
