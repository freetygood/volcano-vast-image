# volcano-vast 프리베이크 이미지 (2026-12-18 WD-ALL-20261218-05·06 · 서버실 관제)
# 목적: vast 기계가 켜질 때마다 pip·가중치 받기 대기 0 — ffmpeg(NVENC) + htdemucs_ft + Whisper large-v3 를 미리 넣음.
# 공개 이미지 = 오픈소스 실행 환경만(비밀값·고유 코드 0).
# 바탕: pytorch 2.4 / CUDA 12.4 / cuDNN 9 (많은 vast 기계가 이 층을 이미 갖고 있어 받기 짧음)
FROM pytorch/pytorch:2.4.0-cuda12.4-cudnn9-runtime

# video = NVENC 라이브러리를 컨테이너에 넣어 달라는 표시(빠지면 «No capable devices» · 10-26 실측 원인 후보)
ENV DEBIAN_FRONTEND=noninteractive \
    NVIDIA_DRIVER_CAPABILITIES=compute,utility,video \
    VAST_MODELS=/opt/models \
    TORCH_HOME=/opt/models/torch \
    XDG_CACHE_HOME=/opt/models/cache \
    PYTHONUNBUFFERED=1

RUN apt-get update \
 && apt-get install -y --no-install-recommends rsync curl ca-certificates xz-utils libsndfile1 \
 && rm -rf /var/lib/apt/lists/*

# ffmpeg 7.1 정적 판(BtbN · gpl · nvenc/nvdec 포함) — 지시서 옵션(-tune hq · -multipass fullres) 들어 있는지 빌드 때 확인
ARG FFMPEG_URL=https://github.com/BtbN/FFmpeg-Builds/releases/download/autobuild-2026-07-31-14-10/ffmpeg-n7.1.5-12-g1fdbca85aa-linux64-gpl-7.1.tar.xz
RUN curl -fsSL "$FFMPEG_URL" -o /tmp/ff.tar.xz \
 && mkdir -p /opt/ffmpeg && tar -xJf /tmp/ff.tar.xz -C /opt/ffmpeg --strip-components=1 && rm /tmp/ff.tar.xz \
 && ln -sf /opt/ffmpeg/bin/ffmpeg /usr/local/bin/ffmpeg && ln -sf /opt/ffmpeg/bin/ffprobe /usr/local/bin/ffprobe \
 && /opt/ffmpeg/bin/ffmpeg -hide_banner -version | head -1 \
 && /opt/ffmpeg/bin/ffmpeg -hide_banner -encoders > /tmp/enc.txt && grep h264_nvenc /tmp/enc.txt \
 && /opt/ffmpeg/bin/ffmpeg -hide_banner -h encoder=h264_nvenc > /tmp/h.txt && grep -e '-multipass' -e '-temporal-aq' /tmp/h.txt \
 && grep -q -- '-multipass' /tmp/h.txt && grep -q -- '-temporal-aq' /tmp/h.txt && rm /tmp/enc.txt /tmp/h.txt
# 바탕 이미지(conda)에 다른 ffmpeg 가 있어도 이 판을 먼저 쓰게
ENV PATH=/opt/ffmpeg/bin:$PATH

# demucs 4.0.1 은 torchaudio<2.1 을 걸어 torch 를 끌어내림 → --no-deps 로 넣고 필요한 것만 따로(바탕 torch 2.4 유지)
# openai-whisper 설치 스크립트가 pkg_resources 를 씀(setuptools 81↑ 에서 빠짐) → 81 아래로 두고 그 환경에서 빌드
RUN pip install --no-cache-dir "setuptools<81" wheel \
 && pip install --no-cache-dir --no-build-isolation openai-whisper==20240930 soundfile \
 && pip install --no-cache-dir --no-deps demucs==4.0.1 openunmix==1.3.0 \
 && pip install --no-cache-dir dora-search einops julius lameenc pyyaml tqdm \
 && python -c "import torch, torchaudio; assert torch.__version__.startswith('2.4'), torch.__version__"

# 가중치 미리 받기(= 불러오기 시험도 겸함): Whisper large-v3(~3GB) · htdemucs_ft(4모델)
RUN python -c "import whisper; whisper._download(whisper._MODELS['large-v3'], '/opt/models/whisper', False)" \
 && python -c "from demucs.pretrained import get_model; get_model('htdemucs_ft')" \
 && ls -la /opt/models/whisper && du -sh /opt/models

# 12-18 공개 저장소: 작업기(vast_job.py)는 이미지에 안 넣음 — 맥 러너가 매번 /work/job 에 실어 보내고 끝나면 기계째 지움

LABEL org.opencontainers.image.source="https://github.com/freetygood/volcano-vast-image" \
      org.opencontainers.image.description="volcano vast 4090 프리베이크(ffmpeg nvenc · htdemucs_ft · whisper large-v3)"
WORKDIR /work
