# syntax=docker/dockerfile:1.7
#
# Production images of the backend (REL-01). One file, three final targets that share
# the module download and build cache:
#
#   docker build --target api     -t cc-api     backend
#   docker build --target worker  -t cc-worker  backend
#   docker build --target migrate -t cc-migrate backend
#
# Static binaries (CGO off), stripped (-s -w: no symbol table, no DWARF), -trimpath (no
# local paths), on distroless/static as the non-root user (uid 65532). No shell, no
# package manager, no source in the final image. Bump the tag and digest together.

ARG GO_IMAGE=golang:1.27.4-trixie@sha256:0265811751813d84b20ece57dc7af6c2f9832595c5e8dc3d138f05aca9f9bf28
ARG RUNTIME_IMAGE=gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5

FROM ${GO_IMAGE} AS build
WORKDIR /src
ENV CGO_ENABLED=0 GOOS=linux GOFLAGS=-mod=readonly GOTOOLCHAIN=local
COPY go.mod go.sum ./
# The module cache is a LAYER, not a cache mount: CI exports layers to the GitHub
# Actions cache (cache-to type=gha, mode=max) but never cache mounts, so a mount here
# re-downloaded every module on every CI build. The layer is keyed by go.mod/go.sum.
RUN go mod download && go mod verify
COPY . .
# VERSION is reported by the API's /healthz (main.version); CI passes the git SHA.
ARG VERSION=0.0.0-dev
# go-build stays a cache mount: it speeds up local rebuilds; in CI the layer above is
# what is reused (the source changes on every commit anyway).
RUN --mount=type=cache,target=/root/.cache/go-build \
    for cmd in api worker migrate; do \
      go build -trimpath -buildvcs=false \
        -ldflags="-s -w -X main.version=${VERSION}" \
        -o /out/${cmd} ./cmd/${cmd} || exit 1; \
    done

FROM ${RUNTIME_IMAGE} AS runtime-base
USER nonroot:nonroot
ENV TZ=UTC

FROM runtime-base AS migrate
COPY --from=build /out/migrate /migrate
ENTRYPOINT ["/migrate"]
CMD ["up"]

FROM runtime-base AS worker
COPY --from=build /out/worker /worker
ENTRYPOINT ["/worker"]

# Last stage: the default target is the API.
FROM runtime-base AS api
COPY --from=build /out/api /api
EXPOSE 8080
ENTRYPOINT ["/api"]
