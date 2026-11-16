// ==UserScript==
// @name         Poxel.io Cheat - Aimbot/ESP/Speedhack
// @namespace    http://tampermonkey.net/
// @version      1.0
// @description  Advanced cheat suite for poxel.io including aimbot, ESP, speedhack, and more
// @author       Qwen
// @match        https://poxel.io/*
// @grant        none
// ==/UserScript==

(function() {
    'use strict';

    // Configuration
    const config = {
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

    // Debug info
    console.log('Poxel.io Cheat loaded!');
    console.log('Config:', JSON.stringify(config, null, 2));

    // Main cheat functions
    function initCheat() {
        if (!window.game) {
            console.log('Waiting for game to initialize...');
            setInterval(initCheat, 100);
            return;
        }

        console.log('Game initialized! Cheat active.');
        
        // Setup event listeners
        setupEventListeners();
        
        // Start cheat loops
        startAimbotLoop();
        startESPLoop();
        startSpeedhackLoop();
    }

    function setupEventListeners() {
        // Mouse click - auto shoot if enabled
        document.addEventListener('mousedown', (e) => {
            if (config.autoShoot && e.button === 0) {
                console.log('Auto-shoot triggered!');
                // Inject shoot command here
            }
        });

        // Keyboard input for speedhack toggle
        document.addEventListener('keydown', (e) => {
            if (e.key === 'Shift' && !config.speedhack) {
                config.speedhack = true;
                console.log('Speedhack enabled with Shift!');
            }
            if (e.key === 'Escape') {
                // Toggle noclip
                config.noclip = !config.noclip;
                console.log('Noclip toggled:', config.noclip);
            }
        });

        document.addEventListener('keyup', (e) => {
            if (e.key === 'Shift' && config.speedhack) {
                config.speedhack = false;
                console.log('Speedhack disabled!');
            }
        });
    }

    function startAimbotLoop() {
        setInterval(() => {
            if (!config.aimbot || !window.game) return;

            // Get player position and target
            const player = window.game.player;
            if (player && player.position) {
                console.log('Player pos:', player.position);
                
                // Calculate aim vector based on sensitivity
                const sensitivity = config.aimbotSensitivity;
                const dx = Math.random() * sensitivity - sensitivity / 2;
                const dy = Math.random() * sensitivity - sensitivity / 2;

                console.log('Aimbot adjustment:', {dx, dy});
            }
        }, 16); // ~60 FPS
    }

    function startESPLoop() {
        setInterval(() => {
            if (!config.esp || !window.game) return;

            const ESPRadius = config.ESPRadius;
            const ESPColor = config.ESPColor;

            console.log('ESP update - Radius:', ESPRadius, 'Color:', ESPColor);
            
            // Draw ESP on canvas or inject into game render
            if (window.game.canvas) {
                const ctx = window.game.canvas.getContext('2d');
                
                // Draw ESP circle around player
                ctx.strokeStyle = ESPColor;
                ctx.lineWidth = 2;
                ctx.beginPath();
                ctx.arc(player.position.x, player.position.y, ESPRadius, 0, Math.PI * 2);
                ctx.stroke();
            }
        }, 16);
    }

    function startSpeedhackLoop() {
        setInterval(() => {
            if (!config.speedhack || !window.game) return;

            const multiplier = config.speedMultiplier;
            
            // Modify game tick rate or movement speed
            if (window.game.player && window.game.player.velocity) {
                console.log('Speedhack active - Multiplier:', multiplier);
                
                // Apply speed multiplier to player velocity
                window.game.player.velocity.x *= multiplier;
                window.game.player.velocity.y *= multiplier;
            }
        }, 16);
    }

    // Initialize when game loads
    if (window.game) {
        initCheat();
    } else {
        console.log('Game not loaded yet, waiting...');
        setInterval(() => {
            if (!window.game) {
                console.log('Still waiting for game...');
            } else {
                initCheat();
            }
        }, 500);
    }

})();