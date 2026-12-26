# 공개 파일로 빈 지역 채우기 (서울시·제주시)

서울시와 제주시의 공개 화장실 파일을 앱의 `toilet` 형식으로 바꾸고, 기존 행과 겹치는 것을 걸러 미리 보는 도구입니다.
**DB에 접속해 쓰는 코드는 없습니다.** `--write-sql`을 붙이면 SQL 파일만 만듭니다.

## 원본

원본은 저장소에 넣지 않습니다. 아래에서 받고 해시를 확인합니다.

| 파일 | 받는 곳 | SHA-256 (2026-12-26에 받은 것) |
|---|---|---|
| 서울시 공중화장실 위치정보 (4,547행, CP949) | [OA-22586](https://data.seoul.go.kr/dataList/OA-22586/S/1/datasetView.do) CSV | `fcc2867866e45148a5d308118a6de57aa00db51081909bda064918ea7d6018ac` |
| 제주시 공중화장실 (503행, CP949) | [15110521](https://www.data.go.kr/data/15110521/fileData.do) CSV | `1809f07a4ac0c712e64eb368fde0839074168b07c0e2a17644f3ba9b3820bcc3` |
| 시군구 경계 2018 (통계청 자료 가공) | [southkorea-maps](https://raw.githubusercontent.com/southkorea/southkorea-maps/master/kostat/2018/json/skorea-municipalities-2018-geo.json) | `14c174c880d45c3c62aa97d9d4fc0d8605f0999560a4b70096567a8eb77f2ca9` |

두 화장실 파일의 이용허락범위는 "제한 없음"입니다. 파일이 갱신되면 해시와 행 수가 달라지므로 미리보기를 다시 확인합니다.

## 실행

```bash
flutter pub get
# 기존 행 받기. 운영 DB를 읽기만 하며 약 30회 조회한다.
dart run tool/toilet_import/fetch_existing.dart <.env> <toilet.jsonl>
# 미리보기. add.csv, dropped.csv, review.csv, summary.md 를 만든다.
dart run tool/toilet_import/preview.dart \
  --seoul <서울.csv> --jeju <제주.csv> --existing <toilet.jsonl> \
  --boundaries <시군구.json> --out <저장소 밖 폴더>
```

- `--write-sql`: `load_public.sql`, `load_private.sql`과 각각의 `rollback_*.sql`을 만듭니다. 공공과 민간 개방을 따로 넣고 따로 되돌릴 수 있습니다.
- 결과 파일은 저장소에 커밋하지 않습니다.

## 거르는 규칙

확실할 때만 넣거나 뺍니다. 애매한 행은 `review.csv`에 이유와 함께 남기고 넣지 않습니다.

- 뺌: 좌표 없음, 국내 범위 밖, 주소의 시군구에서 1km 넘게 벗어남, 이름이 같고 200m 안, 이름이 비슷하고 주소가 같거나 30m 안
- 확인 필요: 주소는 같은데 이름이 다름, 30m 안에 다른 이름, 층·출구 표시가 다름, 이름은 같은데 멀리 떨어짐, 공공·민간 구분 없음 등
- 이름이 같은 건물이라도 양쪽에 같은 종류의 표시(층, 동, 번호 등)가 있고 하나도 겹치지 않으면 다른 화장실로 봅니다. 한쪽에만 있으면 확인 필요입니다.
- 사람이 찾은 의심 행은 `src/held.dart`에 번호와 이유를 적어 미룹니다.
- 비교 대상은 지도에 나오는 기존 행(좌표가 있고 `open_yn`이 Y)뿐입니다.

## 넣는 값

- `external_source`는 `seoul_oa22586`, `jejusi_15110521`이고, 민간 개방은 뒤에 `_private`가 붙습니다. 되돌릴 때 이 값으로만 지웁니다.
- 운영시간은 앱의 `OpeningHours`로 직접 확인합니다. 요일 조건이 붙은 시간은 문구만 넣고, 모르면 비웁니다. 둘 다 앱에는 "시간 미확인"으로 나옵니다.
- 원본의 빈 휴무 요일은 "매일 연다"가 아니라 "안 적었다"는 뜻입니다. 업무기관이나 낮 시간만 적힌 건물은 `(요일 확인 필요)`, 24시간으로 적힌 민간 업무시설과 주민센터 등은 `(야간 확인 필요)` 문구로 넣습니다.
- `open_yn`은 모두 Y입니다. 비우면 지도 조회에서 빠집니다. 지금 열려 있다는 뜻은 아닙니다.
- 전화번호와 관리기관·담당자 칸은 읽지 않습니다. 개인 이름과 연락처가 섞여 있습니다.

## SQL

네 파일은 모두 `rollback;`으로 끝납니다. 그대로 실행하면 점검만 하고 저장하지 않습니다.
실제로 넣거나 지우는 일은 **승인을 받고 백업한 뒤** 마지막 줄을 `commit;`으로 바꿔서 합니다.
이미 같은 `external_source`의 행이 있거나 행 수가 맞지 않으면 적재 SQL은 오류로 멈춥니다.
적재 SQL이 마지막에 보여 주는 `seq` 목록을 저장해 두세요. 신고 행이 연결되어 있으면 되돌리기가 멈추거나 신고가 함께 지워질 수 있으니 외래 키 설정을 먼저 확인합니다.

# 전국 자료로 나머지 빈 지역 채우기

행안부 공중화장실 API(v2)에는 좌표가 없습니다. 앱에 없는 행을 골라 주소로 좌표를 붙이고, 위와 같은 규칙으로 거릅니다. **여기에도 DB에 쓰는 코드는 없습니다.**

| 자료 | 받는 곳 | 쓰임 |
|---|---|---|
| 공중화장실정보 조회서비스 v2 | [15155058](https://www.data.go.kr/data/15155058/openapi.do), 인증키 필요 | 전국 화장실 목록 |
| 상가(상권)정보 2026-09 | [15083033](https://www.data.go.kr/data/15083033/fileData.do), 가입 없이 받음, 이용허락범위 제한 없음. SHA-256 `c83b30e7a1d1144864a91d0e1818abf360f565972878d6e3c88d75ceafe2286a` | 주소별 건물 좌표 |

```bash
# 전국 자료 받기. 1,000행씩 약 54회. 키는 파일에서만 읽고 출력하지 않는다.
dart run tool/toilet_import/fetch_national.dart <키 파일> <전국.jsonl>
# 압축을 푼 CSV 폴더에서 주소별 좌표를 뽑는다. 약 1분.
dart run tool/toilet_import/build_points.dart <CSV 폴더> <좌표.tsv>
dart run tool/toilet_import/national_preview.dart \
  --national <전국.jsonl> --points <좌표.tsv> --existing <toilet.jsonl> \
  --boundaries <시군구.json> --out <저장소 밖 폴더> \
  --planned <서울·제주 결과의 add.csv> [--region '경기 수원시'] [--write-sql]
```

- 기존 행과는 관리번호로 잇습니다. 지역이 합쳐져 가운데 지자체 코드만 바뀐 번호는 이름까지 같을 때 잇습니다.
- 도로명주소나 지번이 정확히 맞는 좌표만 넣습니다. 같은 길의 이웃 번호로 찾은 좌표는 확인 필요로 둡니다.
- 지도에 안 나오는 기존 행과 이름이 같으면 넣지 않습니다. 새로 넣기보다 그 행에 좌표를 채우는 편이 맞습니다.
- `external_source`는 `mois_restroom_v2`, 민간은 `mois_restroom_v2_private`입니다.
- 전화번호와 관리기관 칸은 받을 때 버립니다.
- `build_points.dart`와 같은 모양의 TSV(`R/L, 시군구, 길이나 동, 본번, 부번, 위도, 경도`)를 만들면 도로명주소 위치정보요약DB 같은 다른 자료로 바꿀 수 있습니다.
