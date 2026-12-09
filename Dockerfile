# An image that builds a static HTML site from a SysML v2 model folder:
#
#   docker build -t sysml-publisher .
#   docker run --rm -v "$PWD/model:/model:ro" -v "$PWD/site:/site" sysml-publisher
#
# The image carries both binaries the run needs (DS-1): sysml-publish, and a
# sysml-grpc on PATH, so the entrypoint's default -api local starts a service
# of its own for the run and stops it after (CLI-9). Graphviz's dot is on PATH
# for sysml-view diagrams. The run mounts the model at /model and writes the
# site to /site; extra sysml-publish flags can be appended (they override the
# CMD's -model/-out, e.g. -v, -log-format json, -title via a config file).
FROM golang:1.27-alpine AS build
ENV CGO_ENABLED=0
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY . .
# sysml-publish from this module.
RUN go build -trimpath -o /out/sysml-publish ./cmd/sysml-publish
# sysml-grpc from OpenSysML, at the exact version go.mod pins (§10: client and
# service must be builds of the same tree). `go install pkg@version` computes
# its own requirements, so the module's go.sum needs none of OpenSysML's
# transitive dependencies (our code does not import its commands); the tag's
# archive verifies against sum.golang.org, so no sum-database exception is
# needed here. go install has no -o; GOBIN is where it writes the binary.
RUN mkdir -p /out && GOBIN=/out go install -trimpath \
    github.com/Open-MBEE/OpenSysML/cmd/sysml-grpc@v0.13.0

FROM alpine:3.22
# dot lays sysml-view diagrams out; ca-certificates for a remote -api address
# over TLS.
RUN apk add --no-cache ca-certificates graphviz \
    && addgroup -S sysml && adduser -S -G sysml sysml \
    && mkdir /model /site && chown sysml:sysml /model /site
COPY --from=build /out/sysml-publish /usr/local/bin/sysml-publish
COPY --from=build /out/sysml-grpc /usr/local/bin/sysml-grpc
USER sysml
WORKDIR /home/sysml
# A writable HOME: asciidoctorg's embedded Ruby may use it.
ENV HOME=/home/sysml
VOLUME /model /site
ENTRYPOINT ["sysml-publish"]
CMD ["-api", "local", "-model", "/model", "-out", "/site"]
