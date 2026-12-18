## Summary

<!-- Briefly describe what this PR changes and why. -->

## Type of Change

- [ ] Bug fix
- [ ] New feature or CLI improvement
- [ ] Docker / stack version update
- [ ] Documentation update
- [ ] CI / tooling / refactor

## Testing Performed

<!-- List exact commands you ran and their observed results. -->
- [ ] `./drone test --host` (runs Python unit tests + CLI/script tests)
- [ ] `docker compose -f compose.yaml config -q`
- [ ] `bash -n` / `shellcheck` on modified shell scripts
- [ ] Live container check (`./drone up && ./drone doctor`, if Docker/GPU changes were made)

## Checklist

- [ ] Code follows repository conventions in [CONTRIBUTING.md](https://github.com/yosh-enki/yosh-drone-workspace/blob/main/CONTRIBUTING.md)
- [ ] User-facing changes are reflected in both `README.md` and `README.th.md` (and `docs/` if applicable)
- [ ] Stack changes preserve PX4 ↔ `px4_msgs` ↔ `MicroXRCEAgent` and CUDA ↔ PyTorch ↔ `numpy<2` compatibility
