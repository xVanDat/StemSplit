#import <Foundation/Foundation.h>
#import "StemSeparatorEngine.h"

NS_ASSUME_NONNULL_BEGIN

@interface MDXNetEngine : NSObject <StemSeparatorEngine>

/// modelOutputsInstrumental == YES for UVR-MDX-NET-Inst_HQ_3.onnx (model predicts instrumental, vocal = mix - inst).
/// modelOutputsInstrumental == NO for vocal-target MDX-Net models (e.g. UVR-MDX-NET-Voc_FT.onnx).
- (instancetype)initWithModelPath:(NSString *)modelPath
         modelOutputsInstrumental:(BOOL)outputsInstrumental;

@end

NS_ASSUME_NONNULL_END
