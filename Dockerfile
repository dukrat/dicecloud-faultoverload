# Meteor doesn't like musl so we'll build in the latest node 14 that still has an archived repo (bullseye is messed up)
FROM node:14.21.3-buster-slim as builder

ENV METEOR_ALLOW_SUPERUSER=true \
    METEOR_DISABLE_OPTIMISTIC_CACHING=true \
    METEOR_NO_RELEASE_CHECK=true \
    METEOR_DISABLE_OPLOG=false \
    METEOR_HOME=/base/.meteor

RUN adduser --system --group --home /base mt && chown -R mt:mt /base
WORKDIR /base

# the node image doesn't have the archive repos in it so switch to them
RUN sed -i \
  -e 's|deb.debian.org/debian-security|archive.debian.org/debian-security|g' \
  -e 's|deb.debian.org/debian|archive.debian.org/debian|g' \
  /etc/apt/sources.list
RUN apt-get update && apt-get install --no-install-recommends -y \
    curl ca-certificates openssl git libarchive-tools g++ build-essential procps python3 && \
    apt-get clean && rm -rf /var/lib/apt/lists/*

RUN mkdir -p /base/dc/bundle/programs/server && chown -R mt:mt /base

USER mt
# this is the version specified in .meteor/release
RUN curl -fsSL https://install.meteor.com/\?release\=2.12 -o /tmp/install-meteor.sh && \
    sed -i "s/tar -xzf.*/bsdtar -xf \"\$TARBALL_FILE\" -C \"\$INSTALL_TMPDIR\"/g" /tmp/install-meteor.sh && \
    sh /tmp/install-meteor.sh && rm /tmp/install-meteor.sh

# we will pull right from the source
RUN git clone -b master --single-branch https://github.com/ThaumRystra/DiceCloud DiceCloud
RUN mv /base/DiceCloud/app /base/app
RUN rm -rf /base/DiceCloud
WORKDIR /base/app
RUN export PATH=$PATH:/base/.meteor && \
    meteor npm ci --omit=dev && \
    meteor build --directory /base/dc --architecture os.linux.x86_64 && \
    rm -rf /base/.meteor ~/.npm ~/.cache

# Trim the bundle. fibers is removed here and rebuilt in the runtime stage for musl.
WORKDIR /base/dc/bundle/programs/server
RUN npm install && npm ci --omit=dev && npm uninstall fibers && \
    rm -rf /base/app /base/dc/bundle/programs/server/dev_bundle /base/dc/bundle/programs/web.browser.legacy /base/dc/bundle/programs/web.cordova && \
    find . -type f \( -name "*.md" -o -name "*.ts" -o -name "*.log" -o -name "*.d.ts" \) -delete && \
    find . -type d -name "tests" -exec rm -rf {} + && npm cache clean --force

# ===== STAGE 2: Runtime =====
# use alpine for runtime to get a smaller container
FROM node:14.21.3-alpine3.16 AS runtime

LABEL org.opencontainers.image.title="DiceCloud" \
      org.opencontainers.image.description="DiceCloud v2 master self-hosted build" \
      org.opencontainers.image.source="https://github.com/dukrat/dicecloud-faultoverload" \
      org.opencontainers.image.licenses="GPL-3.0"

RUN apk add python3 make g++ git
RUN adduser -D -h /app -s /bin/sh -u 1001 mt
USER mt
COPY --from=builder --chown=mt:mt /base/dc/bundle /app

WORKDIR /app/programs/server/
RUN npm install fibers
USER root
RUN apk del python3 make g++ && rm -rf /app/.npm /app/.cache

USER mt
WORKDIR /app
# Uploaded images and archived characters are stored in these two folders, which the app
# would otherwise create at start. Having them in the image, owned by the app user, means a
# named volume mounted on them starts out writable. Docker creates a missing mount point as root.
RUN mkdir -p programs/server/assets/app/userImages programs/server/assets/app/archiveCreatures
EXPOSE 3000

CMD ["node", "--trace-warnings", "main.js"]
