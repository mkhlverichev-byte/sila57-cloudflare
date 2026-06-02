# syntax=docker/dockerfile:1.7
# Multi-stage Dockerfile for Render Web Service deployment.
# Builds the Vite client and bundles the Express server, then runs the
# production server against a SQLite database on a persistent disk.

############################
# Stage 1: build
############################
FROM node:20-bookworm-slim AS build

WORKDIR /app

# better-sqlite3 needs a C++ toolchain to build its native binding.
RUN apt-get update \
  && apt-get install -y --no-install-recommends \
       python3 \
       make \
       g++ \
       ca-certificates \
  && rm -rf /var/lib/apt/lists/*

# Install dependencies first (better layer caching).
COPY package.json package-lock.json ./
RUN npm ci

# Copy the rest of the source and build the client + server bundle.
COPY . .
RUN npm run build

# Drop dev dependencies for the runtime image.
RUN npm prune --omit=dev

############################
# Stage 2: runtime
############################
FROM node:20-bookworm-slim AS runtime

ENV NODE_ENV=production \
    PORT=5000 \
    DATABASE_PATH=/var/data/data.db

WORKDIR /app

# Minimal runtime libs for better-sqlite3 (libstdc++ ships in the base image).
RUN apt-get update \
  && apt-get install -y --no-install-recommends ca-certificates \
  && rm -rf /var/lib/apt/lists/*

# Bring in production node_modules and built artifacts only.
COPY --from=build /app/node_modules ./node_modules
COPY --from=build /app/dist ./dist
COPY --from=build /app/package.json ./package.json

# Ensure the persistent-disk mount directory exists at image-build time.
# At runtime, Render mounts the disk over this path. The server also
# creates the directory defensively at boot in case the env var changes.
RUN mkdir -p /var/data

EXPOSE 5000

# Honour PORT if Render injects one; default to 5000 otherwise.
CMD ["node", "dist/index.cjs"]
