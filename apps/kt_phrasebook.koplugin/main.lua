-- Phrasebook: Essential travel phrases in Spanish, French, German, Italian and Portuguese, with pronunciation
_G.KT_APPS = rawget(_G, "KT_APPS") or {}
_G.KT_APPS.phrasebook = function(on_close)
    local K = require("ktkit")
    local P = {
        { "Hello", "Hola (OH-la)", "Bonjour (bon-ZHOOR)", "Hallo (HA-lo)", "Ciao / Buongiorno (bwon-JOR-no)", "Olá (o-LA)" },
        { "Goodbye", "Adiós (a-DYOS)", "Au revoir (oh ruh-VWAR)", "Auf Wiedersehen (owf VEE-der-zay-en)", "Arrivederci (a-ree-ve-DER-chee)", "Adeus (a-DEH-oosh)" },
        { "Please", "Por favor", "S'il vous plaît (seel voo PLEH)", "Bitte (BIT-te)", "Per favore (pair fa-VO-re)", "Por favor" },
        { "Thank you", "Gracias (GRA-syas)", "Merci (mair-SEE)", "Danke (DAN-ke)", "Grazie (GRA-tsee-e)", "Obrigado / Obrigada" },
        { "Yes / No", "Sí / No", "Oui / Non (wee / non)", "Ja / Nein (ya / nine)", "Sì / No", "Sim / Não (seeng / now)" },
        { "Excuse me", "Perdón / Disculpe", "Excusez-moi (ex-kew-zay MWA)", "Entschuldigung (ent-SHOOL-di-gung)", "Mi scusi (mee SKOO-zee)", "Com licença (kong lee-SEN-sa)" },
        { "Do you speak English?", "¿Habla inglés?", "Parlez-vous anglais ?", "Sprechen Sie Englisch?", "Parla inglese?", "Fala inglês?" },
        { "I don't understand", "No entiendo", "Je ne comprends pas", "Ich verstehe nicht", "Non capisco", "Não entendo" },
        { "Where is …?", "¿Dónde está …?", "Où est … ? (oo eh)", "Wo ist …? (vo ist)", "Dov'è …? (do-VEH)", "Onde fica …?" },
        { "the toilet", "el baño", "les toilettes", "die Toilette", "il bagno", "a casa de banho" },
        { "the train station", "la estación de tren", "la gare", "der Bahnhof", "la stazione", "a estação de comboios" },
        { "How much is it?", "¿Cuánto cuesta?", "C'est combien ?", "Wie viel kostet das?", "Quanto costa?", "Quanto custa?" },
        { "The bill, please", "La cuenta, por favor", "L'addition, s'il vous plaît", "Die Rechnung, bitte", "Il conto, per favore", "A conta, por favor" },
        { "A table for two", "Una mesa para dos", "Une table pour deux", "Einen Tisch für zwei", "Un tavolo per due", "Uma mesa para dois" },
        { "Water", "Agua", "De l'eau", "Wasser", "Acqua", "Água" },
        { "Coffee", "Café", "Un café", "Kaffee", "Un caffè", "Um café" },
        { "I would like …", "Quisiera …", "Je voudrais …", "Ich hätte gern …", "Vorrei …", "Queria …" },
        { "I'm allergic to …", "Soy alérgico/a a …", "Je suis allergique à …", "Ich bin allergisch gegen …", "Sono allergico/a a …", "Sou alérgico/a a …" },
        { "Help!", "¡Ayuda!", "Au secours !", "Hilfe!", "Aiuto!", "Socorro!" },
        { "Call a doctor", "Llame a un médico", "Appelez un médecin", "Rufen Sie einen Arzt", "Chiami un medico", "Chame um médico" },
        { "Left / Right / Straight", "Izquierda / Derecha / Recto", "Gauche / Droite / Tout droit", "Links / Rechts / Geradeaus", "Sinistra / Destra / Dritto", "Esquerda / Direita / Em frente" },
        { "Open / Closed", "Abierto / Cerrado", "Ouvert / Fermé", "Offen / Geschlossen", "Aperto / Chiuso", "Aberto / Fechado" },
        { "Good morning", "Buenos días", "Bonjour", "Guten Morgen", "Buongiorno", "Bom dia" },
        { "Good night", "Buenas noches", "Bonne nuit", "Gute Nacht", "Buona notte", "Boa noite" },
        { "My name is …", "Me llamo …", "Je m'appelle …", "Ich heiße …", "Mi chiamo …", "Chamo-me …" },
        { "Numbers 1–5", "uno, dos, tres, cuatro, cinco", "un, deux, trois, quatre, cinq", "eins, zwei, drei, vier, fünf", "uno, due, tre, quattro, cinque", "um, dois, três, quatro, cinco" },
        { "Numbers 6–10", "seis, siete, ocho, nueve, diez", "six, sept, huit, neuf, dix", "sechs, sieben, acht, neun, zehn", "sei, sette, otto, nove, dieci", "seis, sete, oito, nove, dez" },
        { "Today / Tomorrow", "Hoy / Mañana", "Aujourd'hui / Demain", "Heute / Morgen", "Oggi / Domani", "Hoje / Amanhã" },
        { "Cheers!", "¡Salud!", "Santé !", "Prost!", "Salute! / Cin cin!", "Saúde!" },
    }
    local LANGS = { "Spanish", "French", "German", "Italian", "Portuguese" }
    local secs = {}
    for li, ln in ipairs(LANGS) do
        local items = {}
        for _, p in ipairs(P) do items[#items + 1] = { p[1], p[1] .. "\n\n" .. ln .. ":\n" .. p[li + 1], (p[li + 1]:gsub(" %(.*%)", "")) } end
        secs[#secs + 1] = { name = ln, items = items }
    end
    local all = {}
    for _, p in ipairs(P) do
        local t = {}
        for li, ln in ipairs(LANGS) do t[#t + 1] = ln .. ": " .. p[li + 1] end
        all[#all + 1] = { p[1], p[1] .. "\n\n" .. table.concat(t, "\n\n"), "" }
    end
    secs[#secs + 1] = { name = "All languages side by side", items = all }
    K.reference("Phrasebook", secs, on_close, { mandatory = true, font_size = 30 })
end
local WidgetContainer = require("ui/widget/container/widgetcontainer")
return WidgetContainer:extend{ name = "kt_phrasebook", is_doc_only = false }
