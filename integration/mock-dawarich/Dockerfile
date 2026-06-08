# Placeholder. Implement the mock Dawarich service before running compose.
FROM golang:1.22-bookworm
WORKDIR /src
COPY . .
RUN go build -o /usr/local/bin/mock-dawarich .
ENTRYPOINT ["/usr/local/bin/mock-dawarich"]
