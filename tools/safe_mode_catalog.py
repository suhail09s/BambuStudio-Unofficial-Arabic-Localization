"""English fallback for renderers that cannot display Arabic without the DLL.

Keys are gettext source messages, not translated Arabic text or user content.
Keep the Arabic plural rule: native wxWidgets messages still use six forms.
"""
def source_forms(key: str) -> tuple[str, str | None]:
    payload = key.split('\x04', 1)[-1]
    forms = payload.split('\x00', 1)
    return forms[0], forms[1] if len(forms) > 1 else None

def is_english_fallback(key: str, keys: set[str]) -> bool:
    singular, plural = source_forms(key)
    return bool(key) and (key in keys or singular in keys or (plural is not None and plural in keys))

def english_translation(key: str) -> str:
    singular, plural = source_forms(key)
    if plural is None:
        return singular
    return '\x00'.join((plural, singular, plural, plural, plural, plural))

def build_safe_catalog(catalog: dict[str, str], keys: set[str]) -> dict[str, str]:
    return {key: english_translation(key) if is_english_fallback(key, keys) else value
            for key, value in catalog.items()}
