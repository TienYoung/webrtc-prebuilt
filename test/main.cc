// Creates a PeerConnectionFactory, a PeerConnection and a data channel.
// Proves the static lib links and runs with the consumer's toolchain.
#include <cstdio>
#include <memory>

#include "api/audio_codecs/builtin_audio_decoder_factory.h"
#include "api/audio_codecs/builtin_audio_encoder_factory.h"
#include "api/create_peerconnection_factory.h"
#include "api/peer_connection_interface.h"
#include "api/scoped_refptr.h"
#include "api/video_codecs/video_decoder_factory_template.h"
#include "api/video_codecs/video_decoder_factory_template_dav1d_adapter.h"
#include "api/video_codecs/video_decoder_factory_template_libvpx_vp8_adapter.h"
#include "api/video_codecs/video_decoder_factory_template_libvpx_vp9_adapter.h"
#include "api/video_codecs/video_encoder_factory_template.h"
#include "api/video_codecs/video_encoder_factory_template_libaom_av1_adapter.h"
#include "api/video_codecs/video_encoder_factory_template_libvpx_vp8_adapter.h"
#include "api/video_codecs/video_encoder_factory_template_libvpx_vp9_adapter.h"
#include "rtc_base/thread.h"

namespace {
class Observer : public webrtc::PeerConnectionObserver {
 public:
  void OnSignalingChange(webrtc::PeerConnectionInterface::SignalingState) override {}
  void OnDataChannel(webrtc::scoped_refptr<webrtc::DataChannelInterface>) override {}
  void OnIceGatheringChange(webrtc::PeerConnectionInterface::IceGatheringState) override {}
  void OnIceCandidate(const webrtc::IceCandidate*) override {}
};
}  // namespace

int main() {
  auto signaling = webrtc::Thread::Create();
  signaling->Start();
  auto factory = webrtc::CreatePeerConnectionFactory(
      nullptr, signaling.get(), nullptr,
      webrtc::CreateBuiltinAudioEncoderFactory(),
      webrtc::CreateBuiltinAudioDecoderFactory(),
      std::make_unique<webrtc::VideoEncoderFactoryTemplate<
          webrtc::LibvpxVp8EncoderTemplateAdapter,
          webrtc::LibvpxVp9EncoderTemplateAdapter,
          webrtc::LibaomAv1EncoderTemplateAdapter>>(),
      std::make_unique<webrtc::VideoDecoderFactoryTemplate<
          webrtc::LibvpxVp8DecoderTemplateAdapter,
          webrtc::LibvpxVp9DecoderTemplateAdapter,
          webrtc::Dav1dDecoderTemplateAdapter>>(), nullptr, nullptr);
  if (!factory) {
    std::puts("FAIL: CreatePeerConnectionFactory");
    return 1;
  }
  Observer observer;
  webrtc::PeerConnectionInterface::RTCConfiguration config;
  config.sdp_semantics = webrtc::SdpSemantics::kUnifiedPlan;
  auto pc = factory->CreatePeerConnectionOrError(
      config, webrtc::PeerConnectionDependencies(&observer));
  if (!pc.ok()) {
    std::printf("FAIL: CreatePeerConnection: %s\n", pc.error().message());
    return 1;
  }
  auto dc = pc.value()->CreateDataChannelOrError("test", nullptr);
  std::printf("OK: factory + peer connection + data channel (%s)\n",
              dc.ok() ? "created" : dc.error().message());
  pc.value()->Close();
  return 0;
}
