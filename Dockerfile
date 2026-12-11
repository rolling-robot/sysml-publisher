# An image that builds a static HTML site from a SysML v2 model folder:
#
#   docker build -t sysml-publisher .
#   docker run --rm -v "$PWD/model:/model:ro" -v "$PWD/site:/site" sysml-publisher
#
# The image carries both binaries the run needs (DS-1): this tool's Ruby
# launcher with its gems, and a sysml-grpc on PATH — a Go program from the
# OpenSysML repository, still built by Go in the first stage — so the
# entrypoint's default -api local starts a service of its own for the run
# and stops it after (CLI-9). Graphviz's dot is on PATH for sysml-view
# diagrams. The run mounts the model at /model and writes the site to
# /site; extra sysml-publish flags can be appended (they override the
# CMD's -model/-out, e.g. -v, -log-format json, -title via a config file).
FROM golang:1.27-alpine AS service
RUN GOBIN=/out go install -trimpath \
    github.com/Open-MBEE/OpenSysML/cmd/sysml-grpc@v0.13.0

FROM ruby:3.4-slim
# dot lays sysml-view diagrams out; ca-certificates for a remote -api
# address over TLS; adduser is no longer on the slim base (trixie). A C
# toolchain compiles the gems that ship no prebuilt variant (bigdecimal
# at least); it is purged in the same layer, so the image stays slim.
WORKDIR /app
COPY Gemfile Gemfile.lock ./
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        ca-certificates graphviz adduser build-essential \
    && bundle config set --local path vendor/bundle \
    && bundle install --jobs 4 \
    && apt-get purge -y --auto-remove build-essential \
    && rm -rf /var/lib/apt/lists/* /root/.bundle \
    && addgroup --system sysml && adduser --system --ingroup sysml sysml \
    && mkdir /model /site && chown sysml:sysml /model /site
COPY bin/ bin/
COPY lib/ lib/
ENV PATH="/app/bin:${PATH}" BUNDLE_GEMFILE=/app/Gemfile
COPY --from=service /out/sysml-grpc /usr/local/bin/sysml-grpc
USER sysml
WORKDIR /home/sysml
ENTRYPOINT ["bundle", "exec", "sysml-publish"]
# -model/-out match the mounted folders; -api local starts the image's
# sysml-grpc and stops it after.
CMD ["-api", "local", "-model", "/model", "-out", "/site"]
