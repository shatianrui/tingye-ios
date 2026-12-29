#ifndef SHERPA_ONNX_SHIM_H
#define SHERPA_ONNX_SHIM_H
/* vendored from sherpa-onnx v1.10.46 c-api (Apache-2.0) */
#include "sherpa-onnx/c-api/c-api.h"
#include "cargs.h"

#ifdef __cplusplus
extern "C" {
#endif
const SherpaOnnxOfflineTts *TingyeCreateTts(const SherpaOnnxOfflineTtsConfig *config);
const SherpaOnnxGeneratedAudio *TingyeGenerateTts(const SherpaOnnxOfflineTts *tts,
                                                 const char *text, int32_t sid, float speed);
#ifdef __cplusplus
}
#endif
#endif
