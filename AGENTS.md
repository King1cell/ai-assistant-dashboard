# 프로젝트 저장공간 사용 원칙

Mac 내부 저장공간을 아끼기 위해 개발과 검증에 필요한 파일은 이 프로젝트가 있는 볼륨에 둔다. 저장소 루트에서 작업을 시작할 때 아래 설정을 해당 프로세스에 적용한다.

```sh
mkdir -p "$PWD/.codex/cache" "$PWD/.codex/tmp" "$PWD/.codex/work" || exit 1
export TMPDIR="$PWD/.codex/tmp" XDG_CACHE_HOME="$PWD/.codex/cache"
export CLANG_MODULE_CACHE_PATH="$XDG_CACHE_HOME/ModuleCache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"
```

- 빌드·패키지·컴파일 캐시는 `.codex/cache/`, 임시 파일은 `.codex/tmp/`, 조사 자료·테스트용 DB·로그·렌더·검증 결과는 `.codex/work/`에 둔다. `.codex/`는 커밋하지 않는다.
- Xcode 빌드에는 `-derivedDataPath "$PWD/.codex/cache/DerivedData"`와 `-clonedSourcePackagesDirPath "$PWD/.codex/cache/SourcePackages"`를 지정한다. 결과 번들은 `.codex/work/` 아래 실행별 경로를 사용한다.
- SwiftPM 빌드와 테스트에는 `--scratch-path "$PWD/.codex/cache/SwiftBuild"`와 `--cache-path "$PWD/.codex/cache/SwiftPM"`을 지정한다. 다른 도구도 캐시 경로 옵션이 있으면 같은 원칙을 적용한다.
- 대용량 다운로드·빌드·렌더 전에는 `df -h "$PWD" "$HOME"`으로 프로젝트 볼륨과 내부 디스크의 여유 공간을 확인한다. 프로젝트 볼륨을 쓸 수 없으면 내부 디스크로 자동 전환하지 않는다.
- `HOME`과 `CODEX_HOME`은 유지한다. OS 공유 캐시, 시뮬레이터, 기존 AI 앱의 인증·설정·세션은 임의로 이전하거나 삭제하지 않는다.
