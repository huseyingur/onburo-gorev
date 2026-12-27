// ESLint: hata yakalayan kurallar "error" (CI durur); üslup / iyileştirme kuralları "warn"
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
      // Mevcut kodda bulunanlar: temizlendikçe 'error' yapılabilir
      // { a, ...geri } ile alan ayıklamak bilinçli kullanım
      'no-unused-vars': ['warn', { ignoreRestSiblings: true }],
      'react/jsx-key': 'warn',
      'react-hooks/set-state-in-effect': 'warn',
      'react-hooks/refs': 'warn',
      'react-hooks/purity': 'warn',
      'react-hooks/static-components': 'warn',
    },
  },
];

export default config;
