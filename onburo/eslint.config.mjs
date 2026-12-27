// ESLint: "npm run lint" uyarıda da başarısız olur (--max-warnings 0), CI durur.
// Bilinçli istisna: satıra "eslint-disable-line <kural> -- gerekçe" yazın.
import js from '@eslint/js';
import next from 'eslint-config-next/core-web-vitals';
import globals from 'globals';

const config = [
  { ignores: ['.next/**', 'public/**', 'node_modules/**', 'next-env.d.ts'] },
  ...next,
  js.configs.recommended,
  {
    files: ['**/*.{js,jsx,mjs}'],
    languageOptions: { globals: { ...globals.browser, ...globals.node } },
    rules: {
      'no-undef': 'error',
      'react/jsx-no-undef': 'error',
      'react-hooks/rules-of-hooks': 'error',
      // Türkçe metinlerdeki kesme ve tırnak işaretleri sorun değil
      'react/no-unescaped-entities': 'off',
      // PDF / Excel temizliğinde kontrol karakteri bilerek aranıyor
      'no-control-regex': 'off',
      'no-empty': ['error', { allowEmptyCatch: true }],
      // { a, ...geri } ile alan ayıklamak bilinçli kullanım
      'no-unused-vars': ['error', { ignoreRestSiblings: true }],
    },
  },
];

export default config;
