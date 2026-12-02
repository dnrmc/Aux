FROM ubuntu:24.04 AS build

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates curl git unzip xz-utils zip \
    && rm -rf /var/lib/apt/lists/*

ARG FLUTTER_REVISION=d3b14c8769

RUN git clone https://github.com/flutter/flutter.git /opt/flutter \
    && git -C /opt/flutter checkout ${FLUTTER_REVISION}

ENV PATH=/opt/flutter/bin:${PATH}

RUN git config --global --add safe.directory '*' \
    && flutter config --no-analytics \
    && flutter precache --web

WORKDIR /src

COPY pubspec.yaml pubspec.lock ./
COPY packages ./packages
RUN flutter pub get

COPY . .
RUN flutter build web --release --no-web-resources-cdn --no-wasm-dry-run

FROM nginx:1.27-alpine

ENV NAVIDROME_URL=http://host.docker.internal:4533

COPY docker/nginx.conf.template /etc/nginx/templates/default.conf.template
COPY --from=build /src/build/web /usr/share/nginx/html

EXPOSE 80
