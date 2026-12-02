FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl git unzip xz-utils zip \
    build-essential clang cmake ninja-build pkg-config \
    libgtk-3-dev libmpv-dev libsecret-1-dev libjsoncpp-dev liblzma-dev libglu1-mesa \
    && rm -rf /var/lib/apt/lists/*

ARG FLUTTER_REVISION=d3b14c8769

RUN git clone https://github.com/flutter/flutter.git /opt/flutter \
    && git -C /opt/flutter checkout ${FLUTTER_REVISION}

ENV PATH=/opt/flutter/bin:${PATH}

RUN git config --global --add safe.directory '*' \
    && flutter config --no-analytics --enable-linux-desktop \
    && flutter precache --linux
