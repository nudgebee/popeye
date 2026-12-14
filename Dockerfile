# The build stage always runs on the builder's own architecture and Go cross-compiles for
# the target, and the final stage has no RUN, so multi-arch builds need no emulation.
FROM --platform=$BUILDPLATFORM golang:1.26.10-alpine AS build

ARG TARGETOS TARGETARCH

WORKDIR /popeye

# GOTOOLCHAIN=local: build with the image's Go, never a toolchain go.mod asks to
# download, so the stdlib baked into the binary is the one pinned above.
ENV CGO_ENABLED=0 GOTOOLCHAIN=local

# Install full build environment
RUN apk --no-cache add build-base git curl ca-certificates

COPY go.mod go.sum main.go Makefile ./
COPY internal internal
COPY cmd cmd
COPY types types
COPY pkg pkg

RUN GOOS=$TARGETOS GOARCH=$TARGETARCH make build

# OpenShift's restricted-v2 SCC runs the container as a random UID in group 0, so HOME
# is writable by group 0 as well as by the image's own user.
RUN mkdir -p /rootfs/home/nonroot && chown -R 5000:0 /rootfs/home && chmod -R g=u /rootfs/home

# -----------------------------------------------------------------------------
# Red Hat UBI: certification needs a UBI base, the labels below and /licenses.
FROM registry.access.redhat.com/ubi9/ubi-micro

ARG IMAGE_VERSION=0.0.0
ARG IMAGE_RELEASE=1
LABEL name="popeye" \
      maintainer="nudgebee" \
      vendor="nudgebee" \
      version="${IMAGE_VERSION}" \
      release="${IMAGE_RELEASE}" \
      summary="Kubernetes cluster linter" \
      description="Scans live Kubernetes clusters and reports potential resource issues (Nudgebee fork of derailed/popeye)."

# A static Go binary resolves the current user from USER and HOME when the UID is not in
# /etc/passwd, which is always the case for a random UID.
ENV HOME=/home/nonroot USER=nonroot

COPY --from=build /rootfs/ /
COPY --from=build /etc/ssl/certs/ca-certificates.crt /etc/pki/tls/certs/ca-bundle.crt
COPY --from=build /popeye/execs/popeye /bin/popeye
COPY LICENSE NOTICE /licenses/

USER 5000

ENTRYPOINT [ "/bin/popeye" ]
