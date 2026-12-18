// Creates a PeerConnectionFactory, a PeerConnection and a data channel.
// Proves the static lib links and runs with the consumer's toolchain.
#include <cstdio>
#include <memory>

#include "api/audio/audio_device.h"
#include "api/audio/create_audio_device_module.h"
#include "api/audio_codecs/builtin_audio_decoder_factory.h"
#include "api/audio_codecs/builtin_audio_encoder_factory.h"
#include "api/create_peerconnection_factory.h"
#include "api/environment/environment.h"
#include "api/environment/environment_factory.h"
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
  auto network = webrtc::Thread::CreateWithSocketServer();
  network->Start();
  auto signaling = webrtc::Thread::Create();
  signaling->Start();

  // The audio device module must be created on the thread that uses it (the
  // network thread); Debug builds check this.
  webrtc::Environment env = webrtc::CreateEnvironment();
  auto adm = network->BlockingCall([&] {
    return webrtc::CreateAudioDeviceModule(
        env, webrtc::AudioDeviceModule::kPlatformDefaultAudio);
  });

  auto factory = webrtc::CreatePeerConnectionFactory(
      network.get(), signaling.get(), adm,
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
  {
    webrtc::PeerConnectionInterface::RTCConfiguration config;
    config.sdp_semantics = webrtc::SdpSemantics::kUnifiedPlan;
    auto pc = factory->CreatePeerConnectionOrError(
        config, webrtc::PeerConnectionDependencies(&observer));
    if (!pc.ok()) {
      std::printf("FAIL: CreatePeerConnection: %s\n", pc.error().message());
      return 1;
    }
    auto dc = pc.value()->CreateDataChannelOrError("test", nullptr);
    if (!dc.ok()) {
      std::printf("FAIL: CreateDataChannel: %s\n", dc.error().message());
      return 1;
    }
    pc.value()->Close();
  }
  factory = nullptr;
  std::puts("OK: factory + peer connection + data channel");
  network->BlockingCall([&] { adm = nullptr; });
  return 0;
}
