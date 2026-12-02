# aSecOps | معماری ابزارها و یکپارچه‌سازی
_Tool Architecture, Responsibilities & Integration Design_
نسخه 1.0  |  وضعیت: اجراشده + توسعه آینده  |  2026-12-02

## ۱. هدف و معماری عملیاتی
هدف aSecOps این است که ارزیاب فقط IPهای دارای مجوز را در فایل ip.txt قرار دهد و با اجرای یک اسکریپت، کشف میزبان، شناسایی سرویس، آزمون وب، ارزیابی آسیب‌پذیری شبکه و گزارش‌گیری به‌صورت زنجیره‌ای انجام شود. اسکریپت مرکزی با Bash و Python کار می‌کند؛ هر اجرا پوشه مستقل و زمان‌دار دارد.

### جریان فعلی پردازش (As-built)
| # | Stage / Integration | Produced artifact |
|---|---|---|
| 01 | ip.txt / IPv4 validation | `input-validated.txt` |
| 02 | Nmap host discovery | `ip-up-*.txt` |
| 03 | Nmap -sSCV / top 1,000 TCP | `nmap-*.xml  +  services-*.tsv` |
| 04 | httpx HTTP(S) checks | `httpx-*.jsonl  +  web-urls-*.txt` |
| 05 | Nuclei web checks (conditional) | `nuclei-*.jsonl` |
| 06 | Greenbone / GMP (responsive IPs) | `openvas-*.xml  +  gvm-ids.txt` |
| 07 | Report aggregation | `report-*.md  +  scan.log` |

جریان بالا ترتیب واقعی مراحل اسکریپت است. Greenbone از فهرست میزبان‌های پاسخ‌گو تغذیه می‌شود و تنظیمات اسکن آن مستقل از Nmap است.

## ۲. نقش ابزارها و وضعیت اتصال
| ابزار | وظیفه و ورودی / خروجی | وضعیت فعلی |
|---|---|---|
| Subfinder | کشف غیرفعال زیردامنه‌ها از Domain؛ خارج از جریان IPمحور. | نصب؛ غیرفعال |
| Naabu | کشف سریع پورت‌ها؛ مکمل احتمالی Nmap. | نصب؛ غیرفعال |
| Nmap + NSE | کشف میزبان و اسکن ۱۰۰۰ پورت رایج TCP؛ سرویس، نسخه و NSE. | فعال |
| httpx | بررسی HTTP/HTTPS روی کاندیداهای XML ابزار Nmap. | فعال؛ مشروط |
| Nuclei | آزمون Template-based روی URLهای وب؛ خروجی TXT و JSONL. | فعال؛ مشروط |
| Greenbone / OpenVAS | ارزیابی شبکه با Docker و GMP؛ خروجی XML و TXT. | فعال |
| DefectDojo | مدیریت مرکزی، Deduplication و پیگیری رفع یافته‌ها. | برنامه توسعه |

## ۳. قراردادهای یکپارچه‌سازی و جریان داده
| مبدأ → مقصد | قرارداد ورودی/خروجی و رفتار |
|---|---|
| ip.txt → Validator | هر سطر یک IPv4؛ حذف تکراری‌ها و رد CIDR/نام میزبان. نتیجه: input-validated.txt. |
| Validator → Nmap Discovery | ICMP و TCP Probe؛ فقط میزبان‌های پاسخ‌گو به ip-up-*.txt و مراحل بعد راه می‌یابند. |
| Nmap XML → Parser | nmap-*.xml به services-*.tsv و web-candidates-*.txt تبدیل می‌شود. |
| Candidates → httpx → Nuclei | httpx-*.jsonl و web-urls-*.txt؛ در خطای httpx یا نبود URL تأییدشده، اسکریپت می‌تواند از Candidateها استفاده کند. بدون ورودی وب، Nuclei Skip می‌شود. |
| ip-up → Greenbone GMP | gvm-tools از Unix Socket با gvmd ارتباط می‌گیرد؛ Target و Task از نوع Full and fast ساخته می‌شود، Task پایش و گزارش استخراج می‌شود. |
| Nuclei + Greenbone → Report | nuclei-*.jsonl و openvas-*.txt/.xml به گزارش report-*.md و فایل‌های شواهد زمان‌دار تبدیل می‌شوند. |
| Reports → DefectDojo [Future] | طرح: Import/Reimport از Nuclei JSON و OpenVAS XML، با Product/Engagement مشخص و کنترل یافته‌های تکراری. |

## ۴. اجزای استقرار و خروجی‌ها
اجزای اصلی در محیط Staging پیاده‌سازی شده‌اند:

| Component | Path |
|---|---|
| Orchestrator & inputs | `/srv/data.vol/security/automation/{asecops_scan.sh,ip.txt,gvm.ini}` |
| ProjectDiscovery binaries | `/srv/data.vol/security/go/bin/{subfinder,naabu,httpx,nuclei}` |
| Nmap / NSE | `/usr/bin/nmap  |  /usr/share/nmap/scripts/` |
| Greenbone Compose | `/home/devops/greenbone-community-container/compose.yaml` |
| Greenbone persistent data | `/srv/data.vol/docker/volumes/greenbone-community-edition_*` |
| Output per run | `/srv/data.vol/security/automation/results/YYYY-MM-DD_HH-MM-SS/` |

### سیاست‌های اجرایی فعلی
Nmap: -sSCV --top-ports 1000 --version-all و محدودیت نرخ 150 بسته/ثانیه؛ Nuclei: حداکثر 10 درخواست/ثانیه و حذف قالب‌های DoS، fuzz و bruteforce. Greenbone با پروفایل Full and fast و Port List مستقل All IANA assigned TCP اجرا می‌شود. کلیدها و رمز GMP در gvm.ini خصوصی نگهداری می‌شوند (640، گروه GID 1001).

### اجرای عملیاتی و مشاهده گزارش
```bash
cd /srv/data.vol/security/automation
tmux new-session -d -s asecops 'cd /srv/data.vol/security/automation && bash ./asecops_scan.sh'
LATEST=$(ls -dt results/*/ | head -n 1)
tail -n 30 "${LATEST}scan.log"
cat "${LATEST}"/report-*.md
```

## ۵. محدودیت‌ها، کنترل کیفیت و گام بعد
- IP بی‌پاسخ به Discovery الزاماً خاموش نیست؛ موارد Unconfirmed جداگانه بررسی شوند.
- Nmap تنها ۱۰۰۰ پورت رایج TCP را بررسی می‌کند؛ UDP، Virtual Host/SNI و مسیرهای احراز هویت‌شده پوشش کامل ندارند.
- Skip شدن Nuclei نشانه امن بودن نیست؛ نتایج Log در Greenbone آسیب‌پذیری تأییدشده نیستند.
- محدوده مجاز، محدودیت نرخ، جلوگیری از اجرای موازی، محرمانگی gvm.ini و نگهداری شواهد کنترل شوند.

### نمونه اجرای تأییدشده
نمونه اجرای 2026-12-01: ۳۲ IP ورودی، ۱ میزبان پاسخ‌گو، ۲ پورت باز TCP؛ URL وب: صفر، Nuclei: اجرا نشد، Greenbone: ۶ نتیجه Log با Severity=0.0. این نمونه ارزیابی کامل ۳۲ IP نیست.

### برنامه توسعه اولویت‌دار
۱) بازبینی Discovery و پوشش IPهای Unconfirmed؛ ۲) Progress/Timeout و شناسنامه هر اجرا؛ ۳) تکمیل ورودی Domain با Subfinder و Port Discovery اختیاری با Naabu؛ ۴) اتصال فایل‌های Nuclei/OpenVAS به DefectDojo از طریق Import API و گردش‌کار تأیید/رفع.

### طرح اتصال DefectDojo (مرحله بعد)
- برای هر سامانه Product و Engagement مشخص تعریف شود و فایل Nuclei JSON و گزارش OpenVAS XML با Import/Reimport وارد شوند.
- یافته‌ها با Host/Port/URL و نوع Scanner تطبیق داده شوند؛ موارد Log/Info از آسیب‌پذیری‌های قابل اقدام جدا بمانند.
- توکن API و دسترسی شبکه فقط در تنظیمات محرمانه ذخیره شود؛ وضعیت Import و خطاها در scan.log ثبت شود.

### مراجع فنی
- Nmap: https://nmap.org/book/man.html
- ProjectDiscovery: https://docs.projectdiscovery.io/opensource/nuclei/overview
- Greenbone GMP: https://greenbone.github.io/gvm-tools/tools.html
- DefectDojo Nuclei: https://docs.defectdojo.com/supported_tools/parsers/file/nuclei/
- DefectDojo OpenVAS: https://docs.defectdojo.com/supported_tools/parsers/file/openvas/

Operational = فعال در اسکریپت    •    Installed = نصب‌شده ولی استفاده‌نشده    •    Future = در برنامه توسعه
