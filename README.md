# HansolTS | Linux System Check

서버 및 워크스테이션의 하드웨어 사양, CUDA 환경 및 AI 소프트웨어 설치·동작 상태를 확인하는 Linux 기반 검증 도구입니다.

## Hardware Check

Build : ver.261023-2.13

- 서버 및 메인보드 모델 정보 확인
- CPU / Memory / GPU 사양 확인
- Storage / RAID Controller / RAID 구성 확인
- OS / Kernel 정보 확인
- NVIDIA Driver / CUDA Toolkit / cuDNN 정보 확인

## AI Stack Check

Build : ver.26731-1.00

- Docker / NVIDIA Container Toolkit 설치 및 버전 확인
- Conda / Python 환경 확인
- PyTorch / TensorFlow 설치 및 버전 확인
- GPU 인식 및 Matrix / Conv2D 연산 검증
- AI 소프트웨어 동작 검증 결과 출력

## 점검 대상 및 참고 사항

- Ubuntu / Rocky Linux 등 Linux 환경
- dmidecode / pciutils / usbutils 등 시스템 정보 조회 도구
- NVIDIA Driver / CUDA Toolkit / cuDNN
- Docker / NVIDIA Container Toolkit
- Conda / Python / PyTorch / TensorFlow

점검 대상 소프트웨어는 필수 설치 항목이 아니며, 미설치 또는 접근 불가 시 해당 항목이 미설치, 확인 불가 또는 검증 실패로 표시될 수 있습니다.

## RAID 구성 확인

RAID Controller 및 상세 RAID 구성 확인을 위해 해당 컨트롤러에 맞는 관리 유틸리티(StorCLI, PercCLI, mdadm, rcadm, sas3ircu 등)가 필요할 수 있습니다. 미설치 시 RAID Level, Virtual Drive 및 Physical Drive 등의 상세 정보 확인이 제한될 수 있습니다.

## 사용 방법

`~/system_check`에 다운로드한 경우를 기준으로 합니다.

### Hardware Check

```bash
sudo bash ~/system_check/linux_hardware_check.sh
```

### AI Stack Check

```bash
bash ~/system_check/linux_ai_stack_check.sh
```

---

HansolTS | Technical Support Team
