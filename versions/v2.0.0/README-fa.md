# aSecOps IP-based Vulnerability Assessment Pipeline

این بسته برای اسکن **دارایی‌های دارای مجوز** طراحی شده است. ابزارهای موردنیاز روی سرور مقصد: `nmap`, `python3`, ProjectDiscovery `httpx`, `nuclei`, Docker Compose و Greenbone Community Containers.

## نصب اولیه روی سرور

```bash
mkdir -p /srv/data.vol/security/automation
cd /srv/data.vol/security/automation
# فایل‌های این بسته را در این مسیر کپی کنید.
cp ip.txt.example ip.txt
nano ip.txt
cp gvm.ini.example gvm.ini
nano gvm.ini
chown root:1001 gvm.ini
chmod 640 gvm.ini
chmod +x asecops_scan.sh
```

فقط آدرس IP به‌صورت یک IP در هر سطر در `ip.txt` قرار دهید. خطوط خالی و خط‌های `#` پذیرفته می‌شوند؛ CIDR و نام دامنه پذیرفته نمی‌شود.

## اجرا

```bash
cd /srv/data.vol/security/automation
sudo bash ./asecops_scan.sh
```

برای اجرا بدون Greenbone:

```bash
sudo OPENVAS_ENABLED=0 bash ./asecops_scan.sh
```

## خروجی‌ها

در هر اجرا یک دایرکتوری جدید زیر `results/YYYY-MM-DD_HH-MM-SS/` ایجاد می‌شود؛ شامل:

- `ip-up-*.txt`: آدرس‌های پاسخ‌گو در مرحله Host Discovery
- `discovery-*.xml`: پاسخ‌های Host Discovery
- `nmap-*.txt`, `nmap-*.xml`: اسکن تمام پورت‌های TCP با `-sSCV -p- --version-all`
- `services-*.tsv`: پورت‌ها، سرویس‌ها، محصولات و نسخه‌های شناسایی‌شده
- `web-candidates-*.txt`, `web-urls-*.txt`: URLهای حدسی و URLهای HTTP(S) تأییدشده
- `httpx-*.jsonl`: شواهد HTTP(S)
- `nuclei-*.txt`, `nuclei-*.jsonl`: یافته‌های Nuclei
- `openvas-*.txt`, `openvas-*.xml`: یافته‌های Greenbone (درصورت فعال و موفق بودن)
- `report-*.md`: گزارش تلفیقی با خلاصه تعداد یافته‌ها
- `scan.log`: ثبت وضعیت و خطاها

## نکته‌های عملیاتی

1. برای راه‌اندازی خودکار OpenVAS، یک بار `gvm.ini` را با نام کاربری/گذرواژه واقعی Greenbone ایجاد کنید و مجوز آن را به `640` با مالکیت `root:1001` محدود کنید. اسکریپت آن را فقط به کانتینر موقت `gvm-tools` با mount فقط‌خواندنی می‌دهد. هرگز `gvm.ini` را در Git ثبت نکنید.
2. اگر فایل `gvm.ini` وجود نداشته باشد یا `gvmd` فعال نباشد، مراحل Nmap و Nuclei اجرا می‌شوند ولی OpenVAS صریحاً با وضعیت `Skipped` علامت‌گذاری می‌شود.
3. اسکریپت به‌طور پیش‌فرض اسکن پرحجم ولی کنترل‌شده اجرا می‌کند: حداکثر سرعت Nmap 150 بسته/ثانیه و Nuclei حداکثر 10 درخواست/ثانیه. گزینه‌ها: `NMAP_MAX_RATE=...`, `HTTPX_RATE=...`, `NUCLEI_RATE=...`.
4. Nmap فقط **تمام TCP** را اسکن می‌کند؛ اسکن کامل UDP جزو این Pipeline نیست. حتی ابزارهای نصب‌شده و Templateها هم کشف تمامی آسیب‌پذیری‌ها را تضمین نمی‌کنند.
5. Templateهای پیش‌فرض Nuclei اجرا می‌شوند؛ فازهای DoS، fuzz، OAST و headless به‌صورت عمدی فعال نشده‌اند تا خطر اثر عملیاتی و افشای اطلاعات کاهش یابد. نتیجه‌ها نیازمند اعتبارسنجی هستند.
6. Host Discovery بر پایه ICMP و چند TCP probe است؛ میزبان کاملاً فیلترشده ممکن است اشتباهاً Down تشخیص داده شود. همچنین اسکن صرفاً با IP ممکن است Virtual Hostهای وابسته به Host header یا SNI را پوشش ندهد.
7. برای پایدار ماندن اجرای بلندمدت هنگام قطع SSH، اسکریپت را داخل `tmux` یا `screen` اجرا کنید. قبل از اجرای گسترده ابتدا روی چند IP مجاز اعتبارسنجی کنید.

## بررسی اتصال Greenbone قبل از نخستین اجرای کامل

```bash
cd /srv/data.vol/security/automation

docker compose -f /home/devops/greenbone-community-container/compose.yaml run --rm -T --no-deps \
  -v "$PWD/gvm.ini:/tmp/gvm.conf:ro" \
  gvm-tools gvm-cli -c /tmp/gvm.conf socket --socketpath /run/gvmd/gvmd.sock --xml '<get_version/>'
```

این آزمون فقط نسخه سرور Greenbone را می‌خواند. داشتن دسترسی موفق GMP برای ایجاد خودکار Task الزامی است. وقتی اسکن آغاز می‌شود، شناسه‌های `target_id`، `task_id` و `report_id` در فایل `gvm-ids.txt` داخل پوشه اجرا ذخیره می‌شوند تا در صورت قطع ارتباط بتوانید وضعیت Task را بررسی کنید.

## یادداشت آزمون

ساختار Bash و Python بررسی شده و مسیر انتهابه‌انتهای Nmap/httpx/Nuclei و تولید گزارش با ابزارهای شبیه‌سازی‌شده آزمایش شده است. دسترسی مستقیم به سرور مقصد برای آزمون واقعی Greenbone وجود نداشته است و اجرای واقعی روی همان ماشین باید تأیید شود.

## نکته نسخه دوم

در نسخه دوم، بررسی دسترسی `gvm.ini` برای وضعیت تاییدشده `root:1001` و mode `640` اصلاح شده است. فایل‌های مربوط به Greenbone برای اجرای داخل کانتینر در پوشه staging مخصوص با مالکیت UID 1001 قرار می‌گیرند و بعد از پایان اجرای worker به پوشه اصلی گزارش کپی می‌شوند. سایر فایل‌های نتایج خصوصی باقی می‌مانند.
