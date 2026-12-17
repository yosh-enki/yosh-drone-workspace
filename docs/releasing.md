# Building, Tagging, and Releasing Images

Full CUDA + PX4 + Gazebo + PyTorch image builds exceed standard free CI runner
disk limits, so images are built and pushed locally by maintainers using
`./scripts/build-images.sh` and `./scripts/push-images.sh`.

Both scripts share configuration resolution from `scripts/lib/common.sh` with
strict precedence:

1. CLI flags (`--tag`, `--extra-tag`, `--registry`, `--cuda-image`, `--pytorch-index`)
2. Caller environment variables
3. `.env` in the repository root
4. Built-in defaults (`ghcr.io/yosh-enki`, `jazzy-cuda`, CUDA `13.0.3`, `cu130`)

## 1. Pre-Build Checks

Before building a release, verify all host-side tests and config checks pass:

```bash
./drone test --host
docker compose -f compose.yaml config -q
```

Preview the exact build commands without executing them:

```bash
./scripts/build-images.sh --tag "v$(cat VERSION)" --extra-tag jazzy-cuda --dry-run
```

## 2. Build Base & CV Images

```bash
./scripts/build-images.sh --tag "v$(cat VERSION)" --extra-tag jazzy-cuda
```

Useful options:
- `--base-only`: build only `yosh-drone-base`
- `--cv-only`: build only `yosh-drone-cv` on top of an existing `BASE_IMAGE`
- `--no-cache`: force a clean build from scratch

## 3. Smoke-Test Built Images Locally

```bash
./drone up
./drone doctor
./drone build
./drone test
./drone sim --world cv_arena --headless
```

## 4. Push to Registry

Authenticate to GitHub Container Registry (`ghcr.io`, token needs `write:packages`):

```bash
echo "$GITHUB_TOKEN" | docker login ghcr.io -u yosh-enki --password-stdin
./scripts/push-images.sh --tag "v$(cat VERSION)" --extra-tag jazzy-cuda
```

Preview push commands first with `--dry-run`:

```bash
./scripts/push-images.sh --tag "v$(cat VERSION)" --extra-tag jazzy-cuda --dry-run
```

To publish to Docker Hub or another registry instead, set `IMAGE_REGISTRY` in
`.env` or pass `--registry docker.io/<username>`.

## 5. Release Checklist

- [ ] Bump `VERSION`, `CHANGELOG.md`, `ros2_ws/src/drone_cv_starter/package.xml`, and `ros2_ws/src/drone_cv_starter/setup.py`.
- [ ] Confirm `README.md`, `README.th.md`, and `docs/stack-and-versions.md` reflect the pinned stack versions.
- [ ] Verify CI is green on `main`.
- [ ] Build, smoke-test (`./drone doctor`, `./drone test`, `./drone sim`), and push both `v<VERSION>` and `jazzy-cuda` tags.
- [ ] Create annotated Git tag `v<VERSION>` and GitHub Release referencing `CHANGELOG.md`.
