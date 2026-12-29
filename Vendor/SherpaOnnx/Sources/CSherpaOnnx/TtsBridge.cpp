#include "shim.h"

// ORT exceptions must not cross the C ABI into Swift. Swift converts nullptr
// to a recoverable SherpaTTSError; do not log the reader's text.
const SherpaOnnxOfflineTts *TingyeCreateTts(const SherpaOnnxOfflineTtsConfig *config) {
    try {
        return SherpaOnnxCreateOfflineTts(config);
    } catch (...) {
        return nullptr;
    }
}

const SherpaOnnxGeneratedAudio *TingyeGenerateTts(const SherpaOnnxOfflineTts *tts,
                                                 const char *text, int32_t sid, float speed) {
    try {
        return SherpaOnnxOfflineTtsGenerate(tts, text, sid, speed);
    } catch (...) {
        return nullptr;
    }
}
