# Revisão técnica: ÁUDIO (AUD-01..12, F6.xx, PLANO 3.12)

Legenda: [V] = verificado no código/XML do Godot (master 4.8-dev) ou nos docs do Forge; [I] = inferência.
Caminhos relativos a /Users/luan/Documents/GitHub/godot.

## 1. ERROS OU IMPRECISÕES DO CATÁLOGO

- **AUD-01 (AudioStreamPlayer)**
  - [V] Faltam `playback_type` (Default/Stream/Sample, `AuSE::PlaybackType` em servers/audio/audio_server_enums.h) e `volume_linear`. O par `has_stream_playback`/`get_stream_playback` também não aparece.
  - [V] `mix_target` (Stereo/Surround/Center) só faz sentido com saída surround. No Forge deveria ser P3 ou cortado. Hoje está sob "MVP" por estar na mesma linha.
  - [V] `max_polyphony` default = 1 (audio_stream_player_internal.h). `ensure_playback_limit()` **mata o playback mais antigo** (`stream_playbacks[0]`) ao estourar o limite. Não ignora o novo nem faz round-robin.
  - [V] `finished` não vem da thread de áudio. Ele é emitido em `AudioStreamPlayerInternal::process()` (frame do jogo), por polling de `is_playback_active`. Então é quantizado ao frame. Além disso, `finished` dispara **uma vez por lote de playbacks removidos**, não uma vez por som.
  - [V] A pausa segue a árvore. `NOTIFICATION_PAUSED/SUSPENDED` chamam `set_stream_paused(true)` se o nó não processa (`can_process`). Isso é acoplamento com `process_mode`, que o Forge precisa decidir: ECS pausado deve pausar áudio?
- **AUD-02 (AudioStreamPlayer2D)**
  - [V] **`area_mask` está errado no contexto.** Ele NÃO mexe na atenuação. Serve para achar `Area2D` com `audio_bus_override` (`_get_actual_bus()` em scene/2d/audio_stream_player_2d.cpp, via `intersect_point` com `collide_with_areas`). Isso é "zona de reverb/bus por área", e depende de PHY-10, que o catálogo cita (`audio_bus_override`) sem ligar os dois itens. Default `area_mask = 0` (desligado).
  - [V] Faltam `attenuation` (expoente da curva, default 1.0, fórmula `pow(1 - dist/max_distance, attenuation)`, hint EXP_EASING) e `volume_db`. `max_distance` default 2000 px.
  - [V] `panning_strength` default 1.0 e é multiplicado pelo setting global `audio/general/2d_panning_strength` (default 0.5). Fórmula: `pan = clamp(rel.x / screen_size.x, -1, 1) * strength * global * 0.5; pan = clamp(pan + 0.5, 0, 1); L = 1 - pan; R = pan`. O pan é **linear e normalizado pela LARGURA DA TELA (viewport)**, não por `max_distance`. Não há Doppler no 2D. Não há atraso entre ouvidos.
  - [V] Sem listener explícito, o "ouvinte" é o **centro da tela** (`full_canvas_transform.affine_inverse().xform(screen_size*0.5)`), não o nó da câmera. A distância usa o centro da tela, mas o `relative_to_listener` é multiplicado pela escala do canvas (zoom afeta o pan, não a distância). Se há `AudioListener2D`, a posição relativa é rotacionada por `-listener.global_rotation`.
  - [V] É feito **por viewport** (loop sobre `vp->is_audio_listener_2d()`); com vários viewports, usa o **máximo** por canal.
  - [V] O cálculo roda no thread do jogo (`_update_panning` em `NOTIFICATION_INTERNAL_PHYSICS_PROCESS`, ~60 Hz, ou quando o mix_count muda). O volume é passado por `set_playback_bus_exclusive`. Não há interpolação por sample nesse nível. A rampa é feita no mixer (`_mix_step_for_channel`: `p_vol_start` → `p_vol_final`).
  - [V] Existe também filtro high-shelf (`set_playback_highshelf_params`, `attenuation_cutoff_hz`) no servidor, usado pelo 3D. Não é usado no 2D.
- **AUD-03 (AudioListener2D)**: [V] Só tem `make_current/clear_current/is_current` e a propriedade `current`. Não tem parâmetros. O "padrão: câmera" do catálogo está **errado**: o padrão é o centro do viewport/canvas, independente de `Camera2D`. Vale o aviso, porque no ECS o Forge poderia ligar o ouvinte à câmera por conveniência (decisão de design, não paridade).
- **AUD-04 (Formatos)**
  - [V] WAV: formatos reais em `AudioStreamWAV::Format` = 8 bits, 16 bits, IMA_ADPCM, **QOA** (scene/resources/audio/audio_stream_wav.h). "PCM/ADPCM" vale, mas QOA é formato interno do WAV (vem como `FORMAT_QOA` no mesmo recurso), não um formato à parte. O docs XML não traz marca "4.3+" (não verificável aqui).
  - [V] Loop modes: Disabled/Forward/PingPong/Backward. OK. Loop points `loop_begin/loop_end`. OK.
  - [V] OGG Vorbis fica em modules/vorbis (735 linhas no stream). O decodificador vem de thirdparty/libvorbis+libogg. MP3 em modules/mp3 (não "minimp3", o diretório não existe; usa thirdparty/minimp3). Sem Opus/FLAC. O Godot NÃO lê AAC/M4A/CAF. "Apple: AAC/CAF/M4A" é extensão do Forge, não paridade, e deveria ser marcado como tal.
  - [V] Os streams decodificam por `AudioStreamPlaybackResampled` (cúbica, scene/resources/audio/audio_stream.cpp). Cada formato tem seu `mix` e o resample é feito em CPU para o mix rate do servidor. Com AVAudioEngine/`AVAudioFile` o Forge decodifica tudo para PCM e o engine faz a conversão. A semântica de "loop sample-accurate com pontos" exige `AVAudioPlayerNode.scheduleBuffer(options: .loops)` ou segmentos. [I]
- **AUD-05 (Streams especiais)**
  - [V] `AudioStreamGenerator` tem `mix_rate`, `mix_rate_mode` (Output/Input/Custom), `buffer_length` (0.5 s). Entrada por `AudioStreamGeneratorPlayback.push_frame/push_buffer/get_frames_available`. É um ring buffer que o jogo preenche: a thread de áudio só consome. É o item mais sensível a latência.
  - [V] `AudioStreamRandomizer`: `playback_mode` (random evitando repetir / random / sequencial), `random_pitch`, `random_pitch_semitones`, `random_volume_offset_db`, pesos por stream. O catálogo só diz "variação de pitch/volume".
  - [V] `AudioStreamPolyphonic` está **ausente** do catálogo (ver seção 2). Ele é a base do "disparar e esquecer" (AUD-09) no Godot.
  - [V] `AudioStreamPlaylist`, `AudioStreamSynchronized`, `AudioStreamInteractive` vivem em modules/interactive_music (opcional, módulo desligável), não em servers/audio. Fonte: audio_stream_playlist.cpp (402 linhas), audio_stream_synchronized.cpp (318), audio_stream_interactive.cpp (1052).
  - [V] `AudioStreamMicrophone` ok, mas exige permissão de microfone (ver AUD-12).
  - [V] Transições do Interactive, resumo (audio_stream_interactive.h): por par (from_clip, to_clip, com `CLIP_ANY = -1`), `from_time` (Immediate / Next Beat / Next Bar / End), `to_time` (Same Position / Start / Previous Position), `fade_mode` (Disabled / In / Out / Cross / Automatic), `fade_beats`, `use_filler_clip` + `filler_clip`, `hold_previous`, `auto_advance` (Disabled / Enabled / Return to Hold). Limites: `MAX_TRANSITIONS = 63`. Exige **BPM e beat_count/bar_beats no AudioStream** (`get_bpm`, `get_beat_count`, `get_bar_beats`) para calcular "próximo beat/compasso". Isso é metadado de importação do stream (OGG/MP3/WAV têm `bpm`, `beat_count`, `bar_beats`). O catálogo trata "música adaptativa" (AUD-10) como "crossfade entre faixas, camadas", ou seja, **nada disso é crossfade simples**: é um sistema de transições sincronizadas ao beat, mixado dentro da thread de áudio (`AudioStreamPlaybackInteractive::mix`). Também precisa de `switch_to_clip(_by_name)` e `get_current_clip_index` no playback.
- **AUD-06 (Barramentos)**
  - [V] Confere, com ressalvas. Em `AudioServer`: `add_bus/remove_bus/move_bus/set_bus_name`, `volume_db` e `volume_linear`, `mute`, `solo`, `bypass_effects`, `send`, cadeia de efeitos (`add_bus_effect`, `swap_bus_effects`, `set_bus_effect_enabled`), `get_bus_peak_volume_left/right_db`, `bus_layout` (recurso `AudioBusLayout`, `.tres`, project setting `audio/buses/default_bus_layout`), `generate_bus_layout`, `playback_speed_scale`.
  - [V] **Solo é semântica não trivial** (`_mix_step`, servers/audio/audio_server.cpp:131-170): se qualquer bus está em solo, todo bus fora da cadeia de send do solo é silenciado (`soloed` se propaga por `send`). Não é "mute dos outros".
  - [V] **Limites fixos:** `MAX_CHANNELS_PER_BUS = 4` (estéreo + surround), `MAX_BUSES_PER_PLAYBACK = 6`, `LOOKAHEAD_BUFFER_SIZE = 64` (servers/audio/audio_server_constants.h). Um playback só manda para 6 buses simultâneos (necessário para o 2D/3D: o player manda só para o bus escolhido, o `area` troca).
  - [V] **O pico por bus é medido em dB com `AUDIO_PEAK_OFFSET`, com desligamento automático de canal por silêncio** (`audio/buses/channel_disable_threshold_db` = -60 dB, `channel_disable_time` = 2 s): bus inativo não processa efeitos. Otimização que o catálogo não menciona.
  - [V] O mix usa **buffer de 512 frames** (`buffer_size = 512`, audio_server.cpp:1338), independente do buffer do driver.
- **AUD-07 (Efeitos)**
  - [V] Lista real em servers/audio/effects/: Amplify, **Capture**, Chorus, Compressor, Delay, Distortion, EQ (6/10/21), Filter (LowPass, HighPass, BandPass, **BandLimit**, Notch, LowShelf, HighShelf), **HardLimiter**, Limiter, PitchShift, Panner, Phaser, Record, Reverb, SpectrumAnalyzer, StereoEnhance.
  - [V] `AudioEffectLimiter` é **deprecated** (doc/classes/AudioEffectLimiter.xml: "Use AudioEffectHardLimiter instead"). O catálogo lista "Limiter" e omite `HardLimiter`, `Capture` e `BandLimit`. Deve ser HardLimiter.
  - [V] `Record` e `Capture` são de natureza diferente (capturam o áudio do bus para o jogo/arquivo). `Capture` dá o PCM ao jogo em ring buffer (`get_buffer`, `get_frames_available`); é a forma de ler o áudio do mix em tempo real.
  - [V] No Apple, boa parte existe pronta (`AVAudioUnitReverb`, `AVAudioUnitDelay`, `AVAudioUnitDistortion`, `AVAudioUnitEQ`, `AVAudioUnitTimePitch`), mas **não há** chorus, phaser, compressor com sidechain, stereo enhance, hard limiter, panner por efeito, spectrum analyzer prontos: viriam como `AUAudioUnit` próprio ou `AVAudioUnitEffect` com AU built-in (`kAudioUnitSubType_DynamicsProcessor`, `PeakLimiter`), ou código próprio no render block. [I]
  - A paridade de **som** (parâmetros com o mesmo significado) não é possível com AVAudioUnits: os algoritmos do Godot são próprios (reverb_filter.cpp 340 linhas, derivado do Freeverb-like). [I]
- **AUD-08 (Importação)**: [V] O importador de WAV faz trim (`edit/trim`), normalize, loop, `force/8_bit`, `force/mono`, `force/max_rate`, compress mode (PCM/IMA ADPCM/QOA). Para OGG/MP3: `loop`, `loop_offset`, `bpm`, `beat_count`, `bar_beats` (resource_importer_ogg_vorbis.cpp / resource_importer_mp3.cpp). "Cortar silêncio" = `edit/trim` só no WAV. BPM/beat/bar faltam no catálogo (dependência de AUD-05 Interactive).
- **AUD-09 (Pool e disparar e esquecer)**
  - [V] No Godot NÃO existe "tocar sem nó" único. O padrão real é: (a) `AudioStreamPlayer` com `max_polyphony > 1` (chamar `play()` várias vezes); ou (b) `AudioStreamPolyphonic` + `AudioStreamPlaybackPolyphonic.play_stream(stream, from_offset, volume_db, pitch_scale, playback_type, bus)` que devolve ID e tem `stop_stream`, `set_stream_volume/pitch_scale`, `is_stream_playing`; `polyphony` default 32. O catálogo marca MVP, o que é adequado, mas deveria citar o Polyphonic como a referência de paridade (e vem com `playback_type` por chamada e `bus` por chamada, ou seja, o `playOneShot` do Forge **precisa aceitar `bus:`** desde o dia 1).
- **AUD-10**: ver AUD-05: não é "helper", é módulo com máquina de estados na thread de áudio. Subestimado.
- **AUD-11**: [V] O Godot não tem PHAS/áudio espacial Apple. Ok como extensão P3.
- **AUD-12 (Sessão de áudio)**
  - [V] O Godot em iOS só configura categoria e mix: `audio/general/ios/session_category` (Ambient, Multi Route, Play and Record, Playback, Record, Solo Ambient; default 0 = Ambient) e `audio/general/ios/mix_with_others` (default false) em drivers/apple_embedded/godot_app_delegate_service_apple_embedded.mm:100-106. Interrupção É tratada: `onAudioInterruption:` (mesmo arquivo, linhas 96-140) para o driver de áudio no Began e o reinicia no Ended. Não há tratamento de RouteChange (busca verificada). O driver CoreAudio reage a mudança do **dispositivo de saída padrão no macOS** por `AudioObjectAddPropertyListener` em `kAudioHardwarePropertyDefaultOutputDevice` (audio_driver_coreaudio.mm:96-101).
  - Marcar como MVP é correto, mas o "interrupções/rota" é parcialmente **trabalho a mais que o Godot** (rota/fones); manter como lacuna consciente, não paridade. Em macOS não há AVAudioSession: a troca de device é por `AVAudioEngineConfigurationChange`. [I]
- **Contagem**: 12 itens AUD, confere. [V]
- **Faltam no catálogo configurações de projeto** [V] (todas em project_settings.cpp / main.cpp / audio_driver.cpp / audio_server.cpp): `audio/driver/driver`, `audio/driver/mix_rate` (default 44100), `audio/driver/output_latency` (default 15 ms; `.web` 50), `audio/buses/default_bus_layout`, `audio/buses/channel_disable_threshold_db`, `audio/buses/channel_disable_time`, `audio/general/default_playback_type` (Stream/Sample), `audio/general/2d_panning_strength`, `audio/general/ios/session_category`, `audio/general/ios/mix_with_others`, `audio/video/video_delay_compensation_ms`, `audio/general/text_to_speech`.

## 2. ITENS FALTANDO

| Item | O que faz | Prio | Fonte [V] |
|---|---|---|---|
| `AudioStreamPolyphonic` + `AudioStreamPlaybackPolyphonic` | N vozes com IDs, volume/pitch/bus por voz; base do one-shot | P0 (= AUD-09) | scene/resources/audio/audio_stream_polyphonic.cpp (357 l.) |
| `AudioEffectHardLimiter` | limiter atual (o `Limiter` é deprecated) | P2 | servers/audio/effects/audio_effect_hard_limiter.cpp |
| `AudioEffectCapture` | lê o PCM do bus em ring buffer | P2 | audio_effect_capture.cpp |
| `AudioEffectBandLimitFilter` | filtro band-limit | P3 | audio_effect_filter.cpp |
| `playback_type` (Stream/Sample) | ver seção 3 | P3 (Forge: não necessário) | audio_server_enums.h, audio_stream_player_internal.cpp:_is_sample |
| `AudioStreamPlayback` customizável (`_mix`, `_start`, `_seek`, `_get_loop_count`...) | API para streams próprios | P2 | doc/classes/AudioStreamPlayback.xml |
| Parâmetros de playback (`AudioStream.get_parameter_list`, `set_parameter`) | parâmetros por instância (ex. `switch_to_clip` do Interactive) | P2 | audio_stream.h:91-107,183 |
| Metadados `bpm`, `beat_count`, `bar_beats`, `tags` | necessários a Interactive e sincronização com gameplay | P2 | audio_stream.h:188-192 |
| `AudioServer.playback_speed_scale` | time scale global do áudio (slow-mo) | P1 | audio_server.cpp:1033 |
| `AudioServer.get_output_latency`, `get_time_to_next_mix`, `get_time_since_last_mix` | compensação de latência (jogos de ritmo) | P1 | audio_server.cpp:1516-1525 |
| `AudioServer.output_device` / `input_device` / listas / `input_device_active` / `get_input_frames` | seleção de dispositivo, captura | P2 | AudioServer.xml |
| `AudioBusLayout` (recurso) + `set_bus_layout`/`generate_bus_layout` + sinais `bus_layout_changed`/`bus_renamed` | layout de buses como asset | P1 (editor) | audio_bus_layout.cpp (159 l.) |
| `set_enable_tagging_used_audio_streams` | depuração de uso (editor) | P3 | AudioServer.xml |
| `AudioStreamPlayer2D.area_mask` + `Area2D.audio_bus_override/audio_bus_name` | zonas que trocam o bus (ex. caverna com reverb) | P2 | audio_stream_player_2d.cpp:85-126 |
| Pausa de áudio ligada ao pause da árvore | ver seção 1 (AUD-01) | P1 | audio_stream_player_internal.cpp |
| Fade-out curto (64 frames) ao parar/pausar | evita "clique"; está no mixer (LOOKAHEAD) | P1 (detalhe de qualidade) | audio_server.cpp:189-230 |
| Áudio em vídeo (`video_delay_compensation_ms`) | sincronização A/V | P3 | audio_server.cpp:1355 |
| TTS (`audio/general/text_to_speech`) | fala | P3 (`AVSpeechSynthesizer`) | DisplayServer |

## 3. LIÇ��ES DE ARQUITETURA

**Como o Godot estrutura o áudio [V]:**
1. `AudioDriver` (CoreAudio em drivers/coreaudio/audio_driver_coreaudio.mm, 740 linhas): abre um **AudioUnit** (`kAudioUnitSubType_HALOutput` no macOS, `RemoteIO` no iOS) com callback de render. O driver tem `lock/unlock` (um mutex); o callback faz `try_lock` e, se falhar, **escreve silêncio** em vez de bloquear (linhas ~197-226). O buffer é `closest_power_of_2(latency_ms * mix_rate / 1000)`, latência padrão 15 ms, 44100 Hz (ou o rate do hardware, lido do device/`AVAudioSession.sampleRate`).
2. `AudioServer::_driver_process` chama `_mix_step()` em blocos de **512 frames** e copia para o buffer do driver (audio_server.cpp:51-130). Toda a mixagem é na **thread de áudio do SO**: para cada `AudioStreamPlaybackListNode` em uma lista lock-free (`playback_list` com `SafeList`, estado atômico PLAYING / PAUSED / FADE_OUT_TO_PAUSE / FADE_OUT_TO_DELETION / AWAITING_DELETION), o servidor chama `stream_playback->mix()`, aplica pitch, multiplica por volume por bus/canal (rampa de `vol_start` a `vol_final` para evitar clique), soma no bus; depois, por bus, aplica efeitos, mute/solo/volume, mede pico e envia ao `send`.
3. O jogo fala com a thread por: (a) `lock()/unlock()` do driver ao mudar estrutura de buses/efeitos (`set_bus_count`, `add_bus_effect`...); (b) atômicos por playback (pitch, estado, volumes); (c) ring buffers (Generator/Capture/Record/mic). **Tudo que é "por frame" do jogo (posição 2D) é calculado no thread do jogo e enviado como vetor de volumes.** A thread de áudio não conhece a cena.
4. Separação: `AudioStream` (recurso imutável, `instantiate_playback()`) → `AudioStreamPlayback` (estado de leitura, 1 por voz) → `AudioServer` (voz na lista + roteamento) → `AudioStreamPlayer*` (nó: cuida de `max_polyphony`, pausa, autoplay). `AudioStreamPlayerInternal` (354 linhas) é a lógica comum a 2D e 3D.
5. "Sample playback type" [V]: `PLAYBACK_TYPE_SAMPLE` existe para o **backend Web** (WebAudio decodifica e toca o sample no navegador, sem passar pela thread de mix). Implementações de `register_sample`/`start_sample_playback` só existem em platform/web/audio_driver_web.h; o `AudioDriver` base tem stubs vazios. Default do setting: Stream, exceto `.web` = Sample. **Para o Forge/Apple: ignorar. Não implementar `playback_type`** (ou marcar explicitamente "N/A"). Mas a ideia de "voz por tempo real no engine, não em CPU" pode ser útil: AVAudioEngine já é isso.

**O que adotar/evitar com AVAudioEngine [I salvo indicação]:**
- Adotar: o **modelo em camadas** (recurso → playback → voz → bus) e um `playback` por voz; `max_polyphony` por fonte; **roteamento de cada voz para um bus por nome/ID** desde o início; `volume_linear/volume_db`; fade-out curto ao parar.
- Com AVAudioEngine a mixagem **não roda em código do Forge**. Cada bus vira um `AVAudioMixerNode` (ou `AVAudioUnit` + mixer) na cadeia do engine; `send` vira conexão; solo/mute são lógica em Swift que ajusta `outputVolume`. **A semântica de solo do Godot (propaga via sends) precisa ser reimplementada em Swift.** Pico por bus = `installTap` (atraso de buffer, não é por sample). Efeitos por bus = `AVAudioUnit*`. Sem acesso ao PCM mixado no render thread, o `Capture`/`SpectrumAnalyzer`/`Record` ficam via tap.
- **Risco de latência:** `AVAudioEngine` usa buffer do hardware (tipicamente 512 frames a 44,1/48 kHz ≈ 10-12 ms no macOS; `AVAudioSession.setPreferredIOBufferDuration` no iOS). O Godot usa 15 ms. Deixar `preferredIOBufferDuration` configurável.
- Para o **loop sem emenda** e **polifonia alta** (50+ voos de efeitos), `AVAudioPlayerNode` por voz é pesado; um pool de nós ou um `AVAudioSourceNode` com mixer próprio (render block em Swift 6: cuidado com `Sendable`, sem alocar/lock no render) é mais parecido com o Godot. Decidir cedo, porque **muda a forma do bus**. **Esta é a decisão de arquitetura mais importante do áudio e não está no roadmap.**
- Evitar: AudioStreamGenerator via `AVAudioPlayerNode.scheduleBuffer` com pedaços grandes (latência). Para PCM procedural use `AVAudioSourceNode` + ring buffer (análogo ao Godot).
- Swift 6: o render block roda em thread de tempo real, sem ARC/alocação; o estado compartilhado precisa de atômicos (`Synchronization.Atomic`, iOS 18/macOS 15+) ou ring buffer lock-free. Vale um spike. [I]

**O mixer com buses (F6.01) deve vir antes do áudio básico (3.12)?** Resposta: **não precisa vir inteiro antes, mas a ESTRUTURA de bus precisa estar em 3.12.**
- [V] O Godot não tem "AudioSource sem bus": todo player tem `bus` (default "Master") e toda voz é roteada a um bus. 3.12 diz "mixagem simples" sem definir. Se o `AudioSource` do MVP não tiver o campo `bus` (nome ou ID estável), F6.01 muda a API pública e os `.forge.json` (campo novo, migração). [I]
- Recomendo: em 3.12 entregar (a) `AudioBus` mínimo com **Master + N buses nomeados, volume_db, mute e send** (o solo/efeitos/pico ficam na Onda 6); (b) `AudioSource.bus: String = "Master"` no formato de cena e no componente; (c) `playOneShot(_:bus:volume:pitch:)`. Custo pequeno (um `AVAudioMixerNode` por bus). Isso evita retrabalho.
- O recorte do MVP é **razoável no conteúdo** (play/stop/loop/volume/pitch, one-shot, música, sessão), mas **sub-especificado** em: `max_polyphony`/limite de vozes (sem limite, um loop de dano com 200 sons satura), política de "voz mais antiga", pausa junto do jogo, `finished`/callback, loop com pontos, pré-carga/streaming (música longa vs SFX curto: `AVAudioFile` em stream vs buffer na memória; o Godot decodifica Vorbis/MP3 em stream por playback), e tempo (latência). Também falta o **modo de reprodução de música**: `stream_paused` e autoplay.
- A **ordem do PLANO** (3.12 depois de 3.11, perto do fim do MVP, com nota "cortar 3.9/3.12 se atrasar") é coerente, mas se 3.12 for cortado, F2.07 (trilha de áudio) e as Ondas 4-6 ficam sem base (ver seção 4).

## 4. PROBLEMAS DE ORDEM/DEPENDÊNCIA

- **F6.01 (depende de 3.12)**: [I] correto, mas só se 3.12 já tiver o campo `bus` (ver seção 3). Senão, F6.01 tem que reabrir API e formato. Sugestão: 3.12 incluir "bus nomeado e Master".
- **F6.02 (AudioSource espacial e AudioListener)**: depende só de F6.01, mas na verdade precisa de **câmera/viewport** (Onda 2, CAM): o pan do Godot é normalizado pela largura da tela e o ouvinte padrão é o centro do viewport. Faltam dependências: `F2.xx` câmera e zoom (CAM-x), e **PHY-10 (Area2D com audio_bus_override)** para `area_mask`. Também "atenuação e pan" é a parte fácil; a parte trabalhosa é tornar o update por frame (`volume_vector`) dependente do viewport.
- **PLANO 5.8 "Áudio posicional" vs ROADMAP F6.02**: [V] PLANO.md:183 (5.8) e ROADMAP F6.02 descrevem o mesmo trabalho; o PLANO diz que a Fase 5 foi "substituída" pelas Ondas 1-3 (PLANO.md:172), mas 5.8 e a tabela de módulos (PLANO.md:246: "ForgeAudio | 3 (básico), 5 (posicional)") ainda apontam para a Fase 5. Inconsistência: a fonte da verdade deveria ser F6.02 (Onda 6), e 5.8 ficar marcada como histórica.
- **F6.03 (Efeitos, M)**: depende só de F6.01. [I] Falta dependência da **decisão de arquitetura do mixer** (AVAudioUnit vs render próprio); com AVAudioUnit só 6-8 dos 17 efeitos saem rápido.
- **F6.04 (Importação, depende de F5.08)**: [V] F5.08 precisa existir como "pipeline de importação de assets" (não achei o id na leitura rápida; verificar). Mas F6.04 é S; o importador real do Godot tem WAV com trim, normalize, mono, downsample, compressão, e OGG/MP3 com loop/BPM/beats. **BPM/beat_count/bar_beats deveriam ser entregues aqui** porque F6.05 (Interactive) precisa.
- **F6.05 (Randomizer + Playlist + Synchronized + Interactive em um M)**: [V] somente o Interactive tem 1052 linhas (mais que todo o AudioServer de buses de alto nível). Randomizer e Playlist são S, Synchronized é S-M, Interactive é L. Deve ser **dividido**: F6.05a Randomizer/Playlist/Synchronized (M), F6.05b Interactive (L, depende de F6.04 para BPM e de F6.08 "playback customizável").
- **F6.06 (Música adaptativa e crossfade) depende de F6.05**: [I] Ordem invertida para o crossfade simples: crossfade entre faixas não precisa do Interactive e deveria vir **antes** (depende só de F6.01 + fade por voz). O Interactive já é a implementação completa de F6.06. Hoje há sobreposição F6.05(Interactive)/F6.06.
- **F6.07 (Gerador, S)**: [I] depende de F6.01 no roadmap, mas depende mesmo do **modelo de voz** (render block) do mixer. Subestimado se a escolha for `AVAudioSourceNode` (tempo real, Swift 6). Microfone (parte de AUD-05) não tem F6.xx: o catálogo o inclui, o roadmap não.
- **F2.07 (Trilhas de método, Bézier e áudio; eventos; depende de 3.12)**: [V] ANI-03 (P1 para método/Bézier, **P2 para áudio**) e ANI-12 (P1) misturados num item da Onda 2 que depende do áudio básico. Problema de ordem: a trilha de áudio do Godot (`AudioStreamPlayer` com offsets `start/end` de stream por chave) depende de `AudioSource` com **seek, stream por chave, bus e polifonia** e de pausa sincronizada à animação (parar o som quando a animação para/salta, p. ex. ao fazer seek no editor). Isso é mais que 3.12 oferece. Sugestão: **separar a trilha de áudio em F6.xx (depende de F2.06 e F6.01)** e deixar F2.07 só com método/Bézier/eventos. Assim a Onda 2 não depende de áudio. [I para a decisão; V para P1/P2 em GODOT_PARITY.md:276]
- **AUD-12 (sessão de áudio, MVP) sem item de roadmap**: [V] grep em ROADMAP_POS_MVP.md não acha AUD-12 nem AVAudioSession; PLANO 3.12 só diz "efeitos e música". A tarefa deve entrar em 3.12 ou 3.14 (que trata background/perda de device). Interrupção (chamada telefônica), fone desconectado e `AVAudioEngineConfigurationChange` exigem reiniciar o engine e reconectar o grafo; fazer isso sem bus bem definido é retrabalho.
- **AUD-09 (MVP) sem item**: [V] sem ID F; coberto por 3.12 (`playOneShot`). OK se 3.12 incluir.
- **AUD-08/AUD-11/AUD-01 `mix_target`** sem F6.xx: AUD-11 está no backlog (P3), ok.
- **F9.06 (remapeamento de assets por idioma: áudio)**: [I] depende de F6.04 também (recurso de áudio importado), não só F5.06.

## 5. ESFORÇO

Evidência (wc -l, Godot) [V]:
- servers/audio: audio_server.cpp 1969 + .h 383; audio_driver.cpp 251; audio_bus_layout.cpp 159; audio_rb_resampler.cpp 261; audio_filter_sw.cpp 262; effects (todos) ≈ 4.600 linhas (maiores: pitch_shift 372, chorus 362, reverb_filter 340, delay 308, record 297, spectrum 251, compressor 227).
- scene/audio: audio_stream_player.cpp 305; audio_stream_player_internal.cpp 354; scene/2d/audio_stream_player_2d.cpp 462; audio_listener_2d.cpp 119.
- scene/resources/audio: audio_stream.cpp 359; wav 1279; polyphonic 357; randomizer 417; generator 243; microphone 158.
- modules/interactive_music: interactive 1052; playlist 402; synchronized 318.
- Codec: modules/vorbis 735 (stream) + thirdparty; mp3 (stream + minimp3 em thirdparty); drivers/coreaudio/audio_driver_coreaudio.mm 740.
- Forge docs: GODOT_PARITY.md 493 l.; ROADMAP_POS_MVP.md 298 l.; PLANO.md 269 l.
- Total do núcleo Godot de áudio ≈ 13 mil linhas (sem codecs de terceiros).

Comparação com o Forge (tam. do roadmap vs. minha estimativa, inferência):

| Item | Forge | Estimativa | Motivo |
|---|---|---|---|
| 3.12 Áudio básico | (sem tam.) | M | sem bus, limites de voz, loop com pontos, música em stream, sessão |
| F6.01 Mixer com buses | L | L (ok), XL se render próprio | solo com propagação, pico, layout; depende da escolha AVAudioEngine |
| F6.02 Espacial | M | S-M (fórmula simples) | mas depende de câmera/Area2D |
| F6.03 Efeitos | M | **L-XL** | 17 efeitos; ~6 saem de AVAudioUnit, o resto é DSP próprio (≈4,6 mil linhas no Godot) |
| F6.04 Importação | S | **M** | WAV + OGG + MP3, trim/normalize, BPM/beats, compressão |
| F6.05 Randomizer/Playlist/Sync/Interactive | M | **L-XL** | Interactive sozinho 1052 linhas, máquina de transições sincronizada ao beat |
| F6.06 Adaptativa | M | S (se só crossfade) ou já inclusa em F6.05 | sobreposição |
| F6.07 Gerador | S | S-M | AVAudioSourceNode + ring buffer lock-free em Swift 6 |
| Microfone / Capture / Record / Spectrum | não existe | M | permissões, taps |
| AUD-12 Sessão | MVP, sem item | S-M | interrupções, rota, reconexão do grafo |

**Onde o Forge mais subestimou:** F6.03, F6.05 (Interactive), F6.04, e a ausência de itens para AUD-12 e microfone. A soma da Onda 6 ("≈ 5-6 semanas") parece otimista. [I]

