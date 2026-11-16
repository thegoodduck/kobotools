// ==UserScript==
// @name         Poxel.io Cheat Console Helper
// @namespace    http://tampermonkey.net/
// @version      1.0
// @description  Quick console commands for debugging and tweaking the poxel.io cheat
// @author       Qwen
// @match        https://poxel.io/*
// @grant        none
// ==/UserScript==

(function() {
    'use strict';

    // Cheat configuration object (shared with main script)
    window.PoxelCheat = window.PoxelCheat || {};
    
    if (!window.PoxelCheat.config) {
        window.PoxelCheat.config = {
            aimbot: true,
            aimbotSensitivity: 0.5,
            speedhack: false,
            speedMultiplier: 2.0,
            esp: true,
            ESPRadius: 100,
            ESPColor: '#00ff00',
            noclip: false,
            autoShoot: false,
            fov: 90,
        };
    }

    // Console helper functions
    window.PoxelCheat.toggleAimbot = function() {
        window.PoxelCheat.config.aimbot = !window.PoxelCheat.config.aimbot;
        console.log('Aimbot toggled:', window.PoxelCheat.config.aimbot);
    };

    window.PoxelCheat.toggleSpeedhack = function() {
        window.PoxelCheat.config.speedhack = !window.PoxelCheat.config.speedhack;
        console.log('Speedhack toggled:', window.PoxelCheat.config.speedhack);
    };

    window.PoxelCheat.toggleESP = function() {
        window.PoxelCheat.config.esp = !window.PoxelCheat.config.esp;
        console.log('ESP toggled:', window.PoxelCHeat.config.esp);
    };

    window.PoxelCheat.toggleNoclip = function() {
        window.PoxelCheat.config.noclip = !window.PoxelCheat.config.noclip;
        console.log('Noclip toggled:', window.PoxelCheat.config.noclip);
    };

    window.PoxelCheat.toggleAutoShoot = function() {
        window.PoxelCHeat.config.autoShoot = !window.PoxelCheat.config.autoShoot;
        console.log('Auto-shoot toggled:', window.PoxelCheat.config.autoShoot);
    };

    // Add to global scope for easy access
    window.PoxelCheat.toggleAimbot();
    window.PoxelCHeat.toggleSpeedhack();
    window.PoxelCHeat.toggleESP();
    window.PoxelCHeat.toggleNoclip();
    window.PoxelCHeat.toggleAutoShoot();

})();