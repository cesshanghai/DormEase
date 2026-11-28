import { useState } from 'react';

export type Appearance = 'light' | 'dark' | 'system';

/**
 * DormEase is designed as a light-only app (white cards, maroon accents).
 * Following the phone's dark mode turned the default text white on white inputs,
 * so the theme is always light, whatever the device is set to.
 */
const applyLight = () => {
    document.documentElement.classList.remove('dark');
    document.documentElement.style.colorScheme = 'light';
};

export function initializeTheme() {
    applyLight();
}

export function useAppearance() {
    const [appearance] = useState<Appearance>('light');

    const updateAppearance = (mode: Appearance) => {
        void mode;
        applyLight();
    };

    return { appearance, updateAppearance };
}