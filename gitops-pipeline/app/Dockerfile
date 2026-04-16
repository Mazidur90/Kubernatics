# ── Build stage ──────────────────────────────────────────────────────────────
FROM golang:1.22-alpine AS builder

WORKDIR /src

# Cache deps layer separately
COPY go.mod ./
RUN go mod download

COPY . .

ARG VERSION=dev
ARG BUILD_TIME=unknown
ARG GIT_SHA=unknown

RUN CGO_ENABLED=0 GOOS=linux go build \
    -ldflags="-s -w \
      -X main.version=${VERSION} \
      -X main.buildTime=${BUILD_TIME} \
      -X main.gitSHA=${GIT_SHA}" \
    -o /bin/app .

# ── Runtime stage ─────────────────────────────────────────────────────────────
FROM scratch

# Pull in CA certs for HTTPS calls
COPY --from=builder /etc/ssl/certs/ca-certificates.crt /etc/ssl/certs/

COPY --from=builder /bin/app /app

EXPOSE 8080

USER 65534

ENTRYPOINT ["/app"]
