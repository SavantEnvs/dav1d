FROM ghcr.io/savantenvs/base:20261023

ARG COMMIT
ARG REPO_URL
ARG SOURCE_DATE_EPOCH
ARG SANITIZER_FLAGS
ARG COVERAGE_FLAGS=
ARG MAYHEM_JOBS=

# meson/ninja/nasm: dav1d's build system and its x86 assembler (apt, so pinned by SOURCE_DATE_EPOCH).
USER root
RUN [ -n "$SOURCE_DATE_EPOCH" ] && repro-sources-list.sh || true ; \
    apt-get update && apt-get install -yq --no-install-recommends meson ninja-build nasm \
 && rm -rf /var/lib/apt/lists/*

# checkasm (dav1d's asm-vs-C test framework) is a meson wrap that downloads at configure time; build it once from
# a pinned commit (tag v1.2.0) into deps/ (SPEC 6.2 item 19) and let build.sh find it through pkg-config.
ARG CHECKASM_COMMIT=0df02535c7435cf3969ca141c9e3ff7b1c1e6c28
RUN d=/opt/toolchains/deps/checkasm-1.2.0 && mkdir -p "$d" \
 && git clone -q https://code.videolan.org/videolan/checkasm.git "$d/src" \
 && git -C "$d/src" checkout -q "$CHECKASM_COMMIT" \
 && meson setup /tmp/checkasm-build "$d/src" --prefix="$d" --libdir=lib -Dbuildtype=debugoptimized \
      -Dc_args="-g -gdwarf-3" -Ddefault_library=static -Dtests=disabled -Ddocs=disabled \
 && ninja -C /tmp/checkasm-build install && rm -rf /tmp/checkasm-build && chmod -R a+rX "$d"
USER mayhem

WORKDIR /mayhem
COPY --chown=2000:2000 . /mayhem

RUN if [ -x /opt/mayhem/ccache/prefill ]; then /opt/mayhem/ccache/prefill bash mayhem/build.sh; \
    else bash mayhem/build.sh; fi

RUN if [ -f mayhem/test.sh ]; then bash mayhem/test.sh; else echo "no mayhem/test.sh"; fi

LABEL org.opencontainers.image.source="${REPO_URL}" \
      org.opencontainers.image.revision="${COMMIT}" \
      rlenv.tier="commit" \
      rlenv.source_date_epoch="${SOURCE_DATE_EPOCH}" \
      rlenv.user="mayhem"

USER mayhem
WORKDIR /mayhem
