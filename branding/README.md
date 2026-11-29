# Логотип / Logo

Положите сюда файл **`icon.png`** — квадратный PNG, лучше 1024×1024 (минимум 512×512),
без прозрачных углов: iOS сама скругляет иконку. Следующая сборка возьмёт его как иконку
приложения и как логотип в шапке «Настройки → ilvtg». Чтобы вернуть стандартную иконку,
удалите файл.

Проще всего через GitHub: откройте папку `branding` → **Add file → Upload files** →
перетащите `icon.png` → **Commit changes**, затем запустите сборку (Actions → iOS →
Run workflow).

Put a square PNG named `icon.png` here (1024×1024 recommended, at least 512×512, no
transparent corners). The next build uses it as the app icon and as the logo at the top of
Settings → ilvtg. Delete the file to go back to the default icon.

## Варианты иконки / Icon variants

PNG-файлы в `icons/` становятся вариантами иконки, которые можно выбрать в приложении:
Настройки → ilvtg → Оформление → «Иконка приложения…». Имя файла — название варианта
(`02-cherry.png` → IlvCherry, цифры в начале задают порядок). Требования те же: квадрат,
минимум 512×512.

PNG files in `icons/` become icon variants selectable in the app (Settings → ilvtg →
Appearance → "App icon…"). The file name is the variant name; leading digits set the order.
