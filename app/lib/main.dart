import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:battery_plus/battery_plus.dart';
import 'package:camera/camera.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:vibration/vibration.dart';

import 'firebase_options.dart';

// ---------------------------------------------------------------
// SETTINGS - only needed when "Use demo data" is switched OFF
// ---------------------------------------------------------------
// Your Mac's Wi-Fi IP (run: ipconfig getifaddr en0). The phone and Mac
// must be on the same Wi-Fi. Android emulator users: use 10.0.2.2
const String backendUrl = 'http://192.168.1.10:8000';
const String trainNumber = '12952';

// Photo server (describe_server.py) - runs on your Mac, port 8001.
const String describeUrl = 'http://192.168.1.72:8001';

// Your friend's admin dashboard backend (railsetu/backend) - port 8000.
// Use the IP of the computer that runs it (your Mac while testing,
// your friend's laptop on demo day).
const String dashboardUrl = 'http://192.168.1.72:8000';

// Nearest beacon name for the dashboard (same positions as her beacons).
const List<Map<String, dynamic>> dashBeacons = [
  {'label': 'Entrance', 'x': 80.0, 'y': 190.0},
  {'label': 'Stairs', 'x': 215.0, 'y': 175.0},
  {'label': 'Edge Zone', 'x': 330.0, 'y': 250.0},
];

// ---------------------------------------------------------------
// Platform geometry. The map is normalised 0..1 in both directions.
// The top 22% is the track, the yellow line is the platform edge.
// ---------------------------------------------------------------
const double edgeY = 0.22;
const double platformDepthM = 8.0; // metres from the edge to the back wall
const double mapWidthM = 24.0; // metres across the platform
const double mapDepthM = platformDepthM / (1 - edgeY);
const double dangerM = 1.0; // closer than this to the edge = DANGER
const double cautionM = 2.2; // closer than this = CAUTION

const List<Color> levelColors = [
  Color(0xFF2E7D32),
  Color(0xFFEF6C00),
  Color(0xFFC62828),
];
const List<String> levelLabels = ['SAFE', 'CAUTION', 'DANGER'];
const List<String> levelKeys = ['safe', 'caution', 'danger'];

const List<String> amenityIds = ['water', 'bench', 'food', 'exit'];
const Map<String, Offset> amenityPoints = {
  'water': Offset(0.15, 0.55),
  'bench': Offset(0.82, 0.55),
  'food': Offset(0.50, 0.45),
  'exit': Offset(0.88, 0.90),
};
const Map<String, String> amenityEmoji = {
  'water': '💧',
  'bench': '🪑',
  'food': '🍴',
  'exit': '🚪',
};

// ---------------------------------------------------------------
// All spoken text, per language
// ---------------------------------------------------------------
const Map<String, String> ttsCodes = {
  'en': 'en-IN',
  'hi': 'hi-IN',
  'mr': 'mr-IN',
};
const List<String> langOrder = ['en', 'hi', 'mr'];

// ---------------------------------------------------------------
// STATIONS (Mumbai suburban). Every station uses the same platform
// template until its own beacon map is surveyed.
// ---------------------------------------------------------------
const Map<String, String> stationNative = {
  'Churchgate': 'चर्चगेट',
  'Marine Lines': 'मरीन लाइन्स',
  'Charni Road': 'चर्नी रोड',
  'Grant Road': 'ग्रांट रोड',
  'Mumbai Central': 'मुंबई सेंट्रल',
  'Mahalaxmi': 'महालक्ष्मी',
  'Lower Parel': 'लोअर परळ',
  'Prabhadevi': 'प्रभादेवी',
  'Dadar': 'दादर',
  'Matunga Road': 'माटुंगा रोड',
  'Mahim': 'माहीम',
  'Bandra': 'वांद्रे',
  'Khar Road': 'खार रोड',
  'Santacruz': 'सांताक्रुज़',
  'Vile Parle': 'विलेपार्ले',
  'Andheri': 'अंधेरी',
  'Jogeshwari': 'जोगेश्वरी',
  'Ram Mandir': 'राम मंदिर',
  'Goregaon': 'गोरेगाव',
  'Malad': 'मालाड',
  'Kandivali': 'कांदिवली',
  'Borivali': 'बोरिवली',
  'Dahisar': 'दहिसर',
  'Mira Road': 'मीरा रोड',
  'Bhayandar': 'भाईंदर',
  'Naigaon': 'नायगाव',
  'Vasai Road': 'वसई रोड',
  'Nalasopara': 'नालासोपारा',
  'Virar': 'विरार',
  'CSMT': 'सीएसएमटी',
  'Byculla': 'भायखळा',
  'Parel': 'परळ',
  'Kurla': 'कुर्ला',
  'Ghatkopar': 'घाटकोपर',
  'Vikhroli': 'विक्रोळी',
  'Mulund': 'मुलुंड',
  'Thane': 'ठाणे',
  'Dombivli': 'डोंबिवली',
  'Kalyan': 'कल्याण',
  'Vashi': 'वाशी',
  'Panvel': 'पनवेल',
};

// Official railway station codes (used for the train board request).
const Map<String, String> stationCode = {
  'Churchgate': 'CCG', 'Marine Lines': 'MEL', 'Charni Road': 'CYR',
  'Grant Road': 'GTR', 'Mumbai Central': 'BCT', 'Mahalaxmi': 'MX',
  'Lower Parel': 'PL', 'Prabhadevi': 'PBHD', 'Matunga Road': 'MRU',
  'Mahim': 'MM', 'Ram Mandir': 'RMAR', 'Dadar': 'DR',
  'Bandra': 'BA', 'Khar Road': 'KHAR', 'Santacruz': 'STC',
  'Vile Parle': 'VLP', 'Andheri': 'ADH', 'Jogeshwari': 'JOS',
  'Goregaon': 'GMN', 'Malad': 'MDD', 'Kandivali': 'KILE',
  'Borivali': 'BVI', 'Dahisar': 'DIC', 'Mira Road': 'MIRA',
  'Bhayandar': 'BYR', 'Naigaon': 'NIG', 'Vasai Road': 'BSR',
  'Nalasopara': 'NSP', 'Virar': 'VR', 'CSMT': 'CSMT', 'Byculla': 'BY',
  'Parel': 'PR', 'Kurla': 'LTT', 'Ghatkopar': 'GC', 'Vikhroli': 'VK',
  'Mulund': 'MLND', 'Thane': 'TNA', 'Dombivli': 'DI', 'Kalyan': 'KYN',
  'Vashi': 'VSH', 'Panvel': 'PNVL',
};

// ---------------------------------------------------------------
// WESTERN LINE (Churchgate - Virar), in running order.
// The timetable below is a DEMO: real live timings need a railway data source.
// ---------------------------------------------------------------
const List<String> westernLine = [
  'Churchgate', 'Marine Lines', 'Charni Road', 'Grant Road',
  'Mumbai Central', 'Mahalaxmi', 'Lower Parel', 'Prabhadevi', 'Dadar',
  'Matunga Road', 'Mahim', 'Bandra', 'Khar Road', 'Santacruz',
  'Vile Parle', 'Andheri', 'Jogeshwari', 'Ram Mandir', 'Goregaon',
  'Malad', 'Kandivali', 'Borivali', 'Dahisar', 'Mira Road', 'Bhayandar',
  'Naigaon', 'Vasai Road', 'Nalasopara', 'Virar',
];

// Typical fast-train halts (approximate, demo).
const Set<String> westernFastStops = {
  'Churchgate', 'Mumbai Central', 'Dadar', 'Bandra', 'Andheri',
  'Borivali', 'Bhayandar', 'Vasai Road', 'Virar',
};

// Other ways people say or the recogniser writes a station.
const Map<String, String> stationAlias = {
  'mallard': 'Malad',
  'mullad': 'Malad',
  'malar': 'Malad',
  'mala d': 'Malad',
  'mallad': 'Malad',
  'मलाद': 'Malad',
  'boriwali': 'Borivali',
  'bori vali': 'Borivali',
  'borivilli': 'Borivali',
  'kandivalli': 'Kandivali',
  'church gate': 'Churchgate',
  'andheri': 'Andheri',
  'kandivli': 'Kandivali',
  'borivli': 'Borivali',
  'cst': 'CSMT',
  'chhatrapati shivaji': 'CSMT',
  'bombay central': 'Mumbai Central',
  'vasai': 'Vasai Road',
  'nala sopara': 'Nalasopara',
  'santa cruz': 'Santacruz',
  'मलाड': 'Malad',
  'बोरीवली': 'Borivali',
  'कांदीवली': 'Kandivali',
  'मरीन ड्राइव': 'Marine Lines',
  'ग्रँट रोड': 'Grant Road',
  'बांद्रा': 'Bandra',
  'वांद्रा': 'Bandra',
};

const Map<String, Map<String, String>> miscText = {
  'en': {
    'newsWait': 'Getting the latest railway news.',
    'newsIntro': 'Here are the top railway headlines.',
    'newsNone': 'I could not find any railway news right now.',
    'batLow': 'Battery is low, {n} percent. Please charge your phone soon.',
    'batCrit': 'Battery is very low, {n} percent. Please charge your phone now.',
    'netDown': 'The connection to the voice server is lost. Photo descriptions and news may not work until it is back.',
    'netUp': 'The connection is back. Everything works again.',
    'newsErr': 'I could not get the news. Please check the internet and try again.',
    'here': 'Okay. You are at {s} station.',
    'same': 'You are already at {s}. Tell me which station you want to go to.',
    'photo': 'Taking a photo now. Hold the phone steady.',
    'trainsAt': 'Trains at {s} station.',
    'heard': 'I heard: {w}. I did not understand that command. Say instructions to hear what I can do.',
    'stopped': 'Journey stopped.',
    'wlDemo': 'Demo timetable.',
    'wlHead': 'Towards {d}.',
    'wlSlow': 'Slow train in {m} minutes, platform {p}.',
    'wlFast': 'Fast train in {m} minutes, platform {p}.',
    'wlNowSlow': 'Slow train arriving now, platform {p}.',
    'wlNowFast': 'Fast train arriving now, platform {p}.',
    'wlStops': '{d} is {n} stops away by slow train and {f} by fast.',
    'wlStopsSlow': '{d} is {n} stops away. The fast train does not stop there, so take the slow train.',
    'wlSame': 'You are already at {s}.',
    'safety': 'Please keep using your cane or guide. RailSetu assists you and never replaces your cane.',
    'whereNear': 'You are at {s} station, near {b}.',
    'whereNone': 'You are at {s} station. I do not have a beacon signal yet, so I cannot tell exactly where.',
    'coach': 'For the Divyangjan coach, stand at the Divyangjan zone on the platform. Please confirm the exact coach position with station staff.',
  },
  'hi': {
    'newsWait': 'रेलवे की ताज़ा खबरें ला रहा हूँ।',
    'newsIntro': 'ये हैं रेलवे की मुख्य खबरें।',
    'newsNone': 'अभी रेलवे की कोई खबर नहीं मिली।',
    'batLow': 'बैटरी कम है, {n} प्रतिशत। कृपया जल्दी फोन चार्ज करें।',
    'batCrit': 'बैटरी बहुत कम है, {n} प्रतिशत। कृपया अभी फोन चार्ज करें।',
    'netDown': 'वॉइस सर्वर से कनेक्शन टूट गया है। कनेक्शन आने तक फोटो विवरण और खबरें शायद न चलें।',
    'netUp': 'कनेक्शन वापस आ गया है। सब कुछ फिर से काम कर रहा है।',
    'newsErr': 'खबरें नहीं मिल सकीं। इंटरनेट जाँचकर दोबारा कोशिश करें।',
    'here': 'ठीक है। आप {s} स्टेशन पर हैं।',
    'same': 'आप पहले से {s} पर हैं। बताइए किस स्टेशन जाना है।',
    'photo': 'अब फ़ोटो ले रहा हूँ। फ़ोन स्थिर रखिए।',
    'trainsAt': '{s} स्टेशन पर ट्रेनें।',
    'heard': 'मैंने सुना: {w}। मुझे यह आदेश समझ नहीं आया। मैं क्या कर सकता हूँ, यह सुनने के लिए निर्देश बोलिए।',
    'stopped': 'यात्रा रोक दी गई।',
    'wlDemo': 'डेमो समय सारणी।',
    'wlHead': '{d} की दिशा में।',
    'wlSlow': 'धीमी लोकल {m} मिनट में, प्लेटफ़ॉर्म {p}।',
    'wlFast': 'फास्ट लोकल {m} मिनट में, प्लेटफ़ॉर्म {p}।',
    'wlNowSlow': 'धीमी लोकल अभी आ रही है, प्लेटफ़ॉर्म {p}।',
    'wlNowFast': 'फास्ट लोकल अभी आ रही है, प्लेटफ़ॉर्म {p}।',
    'wlStops': '{d} धीमी लोकल से {n} स्टेशन दूर है और फास्ट से {f}।',
    'wlStopsSlow': '{d} {n} स्टेशन दूर है। फास्ट लोकल वहाँ नहीं रुकती, इसलिए धीमी लोकल लें।',
    'wlSame': 'आप पहले से {s} पर हैं।',
    'safety': 'कृपया अपनी छड़ी या साथी का इस्तेमाल जारी रखें। रेलसेतु आपकी मदद करता है, छड़ी की जगह नहीं लेता।',
    'whereNear': 'आप {s} स्टेशन पर हैं, {b} के पास।',
    'whereNone': 'आप {s} स्टेशन पर हैं। अभी बीकन का सिग्नल नहीं मिला, इसलिए सही जगह नहीं बता सकता।',
    'coach': 'दिव्यांगजन डिब्बे के लिए प्लेटफ़ॉर्म पर दिव्यांगजन क्षेत्र में खड़े हों। सही डिब्बे की जगह स्टेशन कर्मचारी से पक्की कर लें।',
  },
  'mr': {
    'newsWait': 'रेल्वेच्या ताज्या बातम्या आणत आहे.',
    'newsIntro': 'ह्या आहेत रेल्वेच्या मुख्य बातम्या.',
    'newsNone': 'आत्ता रेल्वेची कोणतीही बातमी मिळाली नाही.',
    'batLow': 'बॅटरी कमी आहे, {n} टक्के. कृपया लवकर फोन चार्ज करा.',
    'batCrit': 'बॅटरी खूप कमी आहे, {n} टक्के. कृपया आता फोन चार्ज करा.',
    'netDown': 'व्हॉइस सर्व्हरशी कनेक्शन तुटले आहे. कनेक्शन परत येईपर्यंत फोटो वर्णन आणि बातम्या चालणार नाहीत.',
    'netUp': 'कनेक्शन परत आले आहे. सर्व काही पुन्हा चालू आहे.',
    'newsErr': 'बातम्या मिळाल्या नाहीत. इंटरनेट तपासून पुन्हा प्रयत्न करा.',
    'here': 'ठीक आहे. तुम्ही {s} स्थानकावर आहात.',
    'same': 'तुम्ही आधीच {s} वर आहात. कोणत्या स्थानकावर जायचे ते सांगा.',
    'photo': 'आता फोटो घेत आहे. फोन स्थिर ठेवा.',
    'trainsAt': '{s} स्थानकावरील गाड्या.',
    'heard': 'मी ऐकले: {w}. मला हा आदेश समजला नाही. मी काय करू शकतो ते ऐकण्यासाठी सूचना म्हणा.',
    'stopped': 'प्रवास थांबवला.',
    'wlDemo': 'डेमो वेळापत्रक.',
    'wlHead': '{d} च्या दिशेने.',
    'wlSlow': 'स्लो लोकल {m} मिनिटांत, प्लॅटफॉर्म {p}.',
    'wlFast': 'फास्ट लोकल {m} मिनिटांत, प्लॅटफॉर्म {p}.',
    'wlNowSlow': 'स्लो लोकल आता येत आहे, प्लॅटफॉर्म {p}.',
    'wlNowFast': 'फास्ट लोकल आता येत आहे, प्लॅटफॉर्म {p}.',
    'wlStops': '{d} स्लो लोकलने {n} स्थानके दूर आहे आणि फास्टने {f}.',
    'wlStopsSlow': '{d} {n} स्थानके दूर आहे. फास्ट लोकल तिथे थांबत नाही, म्हणून स्लो लोकल घ्या.',
    'wlSame': 'तुम्ही आधीच {s} वर आहात.',
    'safety': 'कृपया तुमची काठी किंवा सोबती वापरत राहा. रेलसेतू तुम्हाला मदत करतो, काठीची जागा घेत नाही.',
    'whereNear': 'तुम्ही {s} स्थानकावर आहात, {b} जवळ.',
    'whereNone': 'तुम्ही {s} स्थानकावर आहात. अजून बीकनचा सिग्नल मिळाला नाही, म्हणून नेमकी जागा सांगता येत नाही.',
    'coach': 'दिव्यांगजन डब्यासाठी प्लॅटफॉर्मवरील दिव्यांगजन क्षेत्रात उभे राहा. डब्याची नेमकी जागा स्टेशन कर्मचाऱ्यांकडून निश्चित करा.',
  },
};



// ---------------------------------------------------------------
// SIGN-IN / ONBOARDING
// ---------------------------------------------------------------
// Real sign-in: Firebase Phone Authentication sends an SMS code.
bool firebaseOk = false;

// Set to true before giving the app to a blind user: then the developer view
// also asks for the helper PIN. For demos it stays false.
const bool pinProtectsDeveloperView = false;

const Map<String, String> languageInvite = {
  'en': 'Welcome to RailSetu. For English, press the top button.',
  'hi': 'हिंदी के लिए बीच का बटन दबाएँ।',
  'mr': 'मराठीसाठी खालचे बटन दाबा.',
};

const Map<String, Map<String, String>> onboardText = {
  'en': {
    'pinAsk': 'Helper, please set a 4 digit PIN. Only you will use it to open settings or sign out.',
    'pinBad': 'Please enter a 4 digit PIN.',
    'stationPrompt': 'Choose the station you use most. You can type it or press Say the station.',
    'phonePrompt':
        'Sign in. Enter your 10 digit mobile number. You can type it, or press Voice and say the digits.',
    'phoneBad':
        'That number is not valid. Please enter a 10 digit mobile number.',
    'otpPrompt': 'We sent a 6 digit code to {phone}. Enter it now.',
    'otpDemo': '',
    'otpBad': 'That code is wrong. Please try again.',
    'smsFail': 'Could not send the code. Check your internet and try again.',
    'smsBusy': 'Too many tries. Please wait a few minutes, then try again.',
    'smsSending': 'Sending the code. Please wait.',
    'noService': 'The sign in service is not set up on this app yet.',
    'otpOk': 'Signed in.',
    'namePrompt': 'What is your name? Type it, or press Voice and say it.',
    'nameBad': 'Please enter your name.',
    'contactPrompt':
        'Add an emergency contact. Enter their name and mobile number, or press Skip.',
    'contactBad': 'The contact number is not valid. Enter 10 digits, or press Skip.',
    'consentPrompt':
        'Before we start. RailSetu uses your camera to describe your surroundings. Photos are not saved. Your position, gestures and alerts are shown to station staff under an anonymous ID, not your name or number. Press I agree to continue.',
    'done':
        'Welcome, {name}. RailSetu is ready. Tap anywhere to hear your surroundings.',
    'back': 'Welcome back, {name}.',
    'signedOut': 'You are signed out.',
    'said': 'You said: {text}',
  },
  'hi': {
    'pinAsk': 'सहायक कृपया 4 अंकों का पिन बनाइए। सेटिंग खोलने या साइन आउट करने के लिए सिर्फ आप इसका उपयोग करेंगे।',
    'pinBad': 'कृपया 4 अंकों का पिन दर्ज करें।',
    'stationPrompt': 'वह स्टेशन चुनिए जो आप सबसे ज़्यादा इस्तेमाल करते हैं। आप टाइप कर सकते हैं या स्टेशन बोलें दबाएँ।',
    'phonePrompt':
        'साइन इन करें। अपना 10 अंकों का मोबाइल नंबर दर्ज करें। आप टाइप कर सकते हैं, या वॉइस दबाकर अंक बोल सकते हैं।',
    'phoneBad':
        'यह नंबर सही नहीं है। कृपया 10 अंकों का मोबाइल नंबर दर्ज करें।',
    'otpPrompt': 'हमने {phone} पर 6 अंकों का कोड भेजा है। अभी दर्ज करें।',
    'otpDemo': '',
    'otpBad': 'कोड गलत है। कृपया दोबारा कोशिश करें।',
    'smsFail': 'कोड नहीं भेजा जा सका। इंटरनेट जाँचें और दोबारा कोशिश करें।',
    'smsBusy': 'बहुत ज़्यादा कोशिशें। कुछ मिनट रुककर दोबारा कोशिश करें।',
    'smsSending': 'कोड भेजा जा रहा है। कृपया प्रतीक्षा करें।',
    'noService': 'साइन इन सेवा अभी इस ऐप में सेट नहीं है।',
    'otpOk': 'साइन इन हो गया।',
    'namePrompt': 'आपका नाम क्या है? टाइप करें, या वॉइस दबाकर बोलें।',
    'nameBad': 'कृपया अपना नाम दर्ज करें।',
    'contactPrompt':
        'आपातकालीन संपर्क जोड़ें। उनका नाम और मोबाइल नंबर दर्ज करें, या छोड़ें दबाएँ।',
    'contactBad': 'संपर्क नंबर सही नहीं है। 10 अंक दर्ज करें, या छोड़ें दबाएँ।',
    'consentPrompt':
        'शुरू करने से पहले। रेलसेतु आपके आसपास का वर्णन करने के लिए कैमरे का उपयोग करता है। फ़ोटो सहेजी नहीं जातीं। आपकी स्थिति, इशारे और अलर्ट स्टेशन कर्मचारियों को बिना नाम या नंबर के, गुमनाम पहचान के साथ दिखते हैं। जारी रखने के लिए मैं सहमत हूँ दबाएँ।',
    'done':
        'स्वागत है, {name}। रेलसेतु तैयार है। आसपास की जानकारी के लिए कहीं भी टैप करें।',
    'back': 'वापसी पर स्वागत है, {name}।',
    'signedOut': 'आप साइन आउट हो गए हैं।',
    'said': 'आपने कहा: {text}',
  },
  'mr': {
    'pinAsk': 'सहाय्यक, कृपया 4 अंकी पिन तयार करा. सेटिंग उघडण्यासाठी किंवा साइन आउट करण्यासाठी फक्त तुम्ही तो वापराल.',
    'pinBad': 'कृपया 4 अंकी पिन टाका.',
    'stationPrompt': 'तुम्ही सर्वात जास्त वापरता ते स्थानक निवडा. टाइप करा किंवा स्थानक सांगा दाबा.',
    'phonePrompt':
        'साइन इन करा. तुमचा 10 अंकी मोबाइल नंबर टाका. तुम्ही टाइप करू शकता, किंवा व्हॉइस दाबून अंक बोलू शकता.',
    'phoneBad': 'हा नंबर बरोबर नाही. कृपया 10 अंकी मोबाइल नंबर टाका.',
    'otpPrompt': 'आम्ही {phone} वर 6 अंकी कोड पाठवला आहे. आता टाका.',
    'otpDemo': '',
    'otpBad': 'कोड चुकीचा आहे. कृपया पुन्हा प्रयत्न करा.',
    'smsFail': 'कोड पाठवता आला नाही. इंटरनेट तपासा आणि पुन्हा प्रयत्न करा.',
    'smsBusy': 'खूप प्रयत्न झाले. काही मिनिटे थांबून पुन्हा प्रयत्न करा.',
    'smsSending': 'कोड पाठवत आहे. कृपया थांबा.',
    'noService': 'साइन इन सेवा अजून या अॅपमध्ये सेट नाही.',
    'otpOk': 'साइन इन झाले.',
    'namePrompt': 'तुमचे नाव काय आहे? टाइप करा, किंवा व्हॉइस दाबून सांगा.',
    'nameBad': 'कृपया तुमचे नाव टाका.',
    'contactPrompt':
        'आपत्कालीन संपर्क जोडा. त्यांचे नाव आणि मोबाइल नंबर टाका, किंवा वगळा दाबा.',
    'contactBad': 'संपर्क नंबर बरोबर नाही. 10 अंक टाका, किंवा वगळा दाबा.',
    'consentPrompt':
        'सुरू करण्यापूर्वी. रेलसेतू तुमच्या आजूबाजूचे वर्णन करण्यासाठी कॅमेरा वापरतो. फोटो साठवले जात नाहीत. तुमचे स्थान, इशारे आणि अलर्ट स्टेशन कर्मचाऱ्यांना नाव किंवा नंबरशिवाय, अनामिक ओळखीसह दिसतात. पुढे जाण्यासाठी मी सहमत आहे दाबा.',
    'done':
        'स्वागत आहे, {name}. रेलसेतू तयार आहे. आजूबाजूच्या माहितीसाठी कुठेही टॅप करा.',
    'back': 'पुन्हा स्वागत आहे, {name}.',
    'signedOut': 'तुम्ही साइन आउट झाला आहात.',
    'said': 'तुम्ही म्हणालात: {text}',
  },
};


const Map<String, String> langLabels = {
  'en': 'English',
  'hi': 'हिंदी',
  'mr': 'मराठी',
};

const Map<String, Map<String, String>> strings = {
  'en': {
    'welcome':
        'RailSetu ready. Drag the dot toward the platform edge to hear warnings, or press play walkthrough.',
    'around': 'The platform ahead is clear. There is a bench on your right.',
    'safe': 'Safe. You are away from the platform edge.',
    'caution': 'Caution. You are approaching the platform edge.',
    'danger': 'Danger! Platform edge very close. Step back now.',
    'checking': 'Checking train status.',
    'onTime': 'Train {name} is running on time.',
    'late': 'Train {name} is running {n} minutes late.',
    'trainError': 'Could not get train status. Please try again.',
    'langSet': 'English selected.',
    'dir0': 'straight ahead',
    'dir1': 'ahead on your right',
    'dir2': 'on your right',
    'dir3': 'behind you on the right',
    'dir4': 'behind you',
    'dir5': 'behind you on the left',
    'dir6': 'on your left',
    'dir7': 'ahead on your left',
    'am_water': 'Water filter',
    'am_bench': 'Bench',
    'am_food': 'Food stall',
    'am_exit': 'Exit stairs',
    'amenityMsg': '{name}: {m} metres, {dir}.',
    'scanning': 'Taking a photo. Hold the phone steady.',
    'noPhoto': 'No photo taken.',
    'sceneError': 'Could not analyse the photo. Please try again. If it keeps failing, ask someone nearby for help.',
    'sosSent': 'SOS sent. Help is being alerted.',
    'trainNext': 'Next train: {name}, platform {p}, {when}.',
    'trainNow': 'arriving now',
    'trainIn': 'in {m} minutes',
    'trainNone': 'No train information right now.',
    'trainErr': 'Could not reach the train board.',
    'signIntro': 'The sign says: {text}',
    'signNone': 'I could not read any text. Try again, closer to the sign.',
    'signErr': 'Could not read the sign. Please try again.',
    'voiceNo': 'I did not catch that. Please try again.',
    'voiceUnavail': 'Voice commands are not available on this device.',
    'ready':
        'RailSetu is ready. Tap anywhere to hear your surroundings. Press the Voice button and say instructions to hear all commands.',
    'helpText':
        'RailSetu helps you, but keep using your cane or guide. Tap: hear your surroundings. Double tap: danger check. Long press: next trains. Swipe up: find water, bench, food or exit. Swipe down: repeat. Swipe left or right: change language. Hold two fingers for one second, or shake the phone three times, for S O S. Or press Voice and say a command.',
    'sceneNone': 'I do not see anything notable around you.',
    'sceneIntro': 'Around you: {items}.',
  },
  'hi': {
    'welcome':
        'रेलसेतु तैयार है। चेतावनी सुनने के लिए बिंदु को प्लेटफ़ॉर्म के किनारे की ओर खींचें, या वॉकथ्रू चलाएँ।',
    'around': 'आपके सामने प्लेटफ़ॉर्म साफ़ है। दाईं ओर एक बेंच है।',
    'safe': 'सुरक्षित। आप प्लेटफ़ॉर्म के किनारे से दूर हैं।',
    'caution': 'सावधान। आप प्लेटफ़ॉर्म के किनारे के पास आ रहे हैं।',
    'danger': 'ख़तरा! प्लेटफ़ॉर्म का किनारा बहुत पास है। अभी पीछे हटिए।',
    'checking': 'ट्रेन की स्थिति देखी जा रही है।',
    'onTime': 'ट्रेन {name} समय पर चल रही है।',
    'late': 'ट्रेन {name} {n} मिनट देरी से चल रही है।',
    'trainError': 'ट्रेन की जानकारी नहीं मिल सकी। कृपया दोबारा कोशिश करें।',
    'langSet': 'हिंदी चुनी गई।',
    'dir0': 'सीधे आगे',
    'dir1': 'आगे दाईं ओर',
    'dir2': 'दाईं ओर',
    'dir3': 'पीछे दाईं ओर',
    'dir4': 'पीछे',
    'dir5': 'पीछे बाईं ओर',
    'dir6': 'बाईं ओर',
    'dir7': 'आगे बाईं ओर',
    'am_water': 'पानी का फ़िल्टर',
    'am_bench': 'बेंच',
    'am_food': 'खाने का स्टॉल',
    'am_exit': 'बाहर जाने की सीढ़ियाँ',
    'amenityMsg': '{name}: {m} मीटर, {dir}।',
    'scanning': 'फ़ोटो ली जा रही है। फ़ोन स्थिर रखें।',
    'noPhoto': 'कोई फ़ोटो नहीं ली गई।',
    'sceneError': 'फ़ोटो का विश्लेषण नहीं हो सका। कृपया दोबारा कोशिश करें। बार-बार हो तो आसपास किसी से मदद लें।',
    'sosSent': 'SOS भेज दिया गया है। मदद बुलाई जा रही है।',
    'trainNext': 'अगली ट्रेन: {name}, प्लेटफ़ॉर्म {p}, {when}।',
    'trainNow': 'अभी आ रही है',
    'trainIn': '{m} मिनट में',
    'trainNone': 'अभी ट्रेन की जानकारी नहीं है।',
    'trainErr': 'ट्रेन बोर्ड से जुड़ नहीं सका।',
    'signIntro': 'बोर्ड पर लिखा है: {text}',
    'signNone': 'कोई लिखावट नहीं पढ़ सका। बोर्ड के पास जाकर दोबारा कोशिश करें।',
    'signErr': 'बोर्ड नहीं पढ़ सका। कृपया दोबारा कोशिश करें।',
    'voiceNo': 'मैं समझ नहीं पाया। कृपया दोबारा बोलें।',
    'voiceUnavail': 'इस डिवाइस पर आवाज़ से कमांड उपलब्ध नहीं है।',
    'ready':
        'रेलसेतु तैयार है। आसपास की जानकारी के लिए कहीं भी टैप करें। सभी कमांड सुनने के लिए वॉइस दबाएँ और निर्देश बोलें।',
    'helpText':
        'रेलसेतु आपकी मदद करता है, लेकिन अपनी छड़ी या साथी की मदद लेते रहिए। टैप: आसपास की जानकारी। दो बार टैप: ख़तरे की जाँच। देर तक दबाएँ: अगली ट्रेनें। ऊपर स्वाइप: पानी, बेंच, खाना या निकास। नीचे स्वाइप: दोहराएँ। बाएँ या दाएँ स्वाइप: भाषा बदलें। एस ओ एस के लिए दो उँगलियाँ एक सेकंड दबाए रखें, या फ़ोन तीन बार हिलाएँ। या वॉइस दबाकर कमांड बोलें।',
    'sceneNone': 'आपके आसपास कुछ ख़ास नहीं दिख रहा।',
    'sceneIntro': 'आपके आसपास: {items}।',
  },
  'mr': {
    'welcome':
        'रेलसेतू तयार आहे. इशारे ऐकण्यासाठी ठिपका प्लॅटफॉर्मच्या काठाकडे ओढा, किंवा वॉकथ्रू सुरू करा.',
    'around': 'तुमच्या समोर प्लॅटफॉर्म मोकळा आहे. उजवीकडे एक बाक आहे.',
    'safe': 'सुरक्षित. तुम्ही प्लॅटफॉर्मच्या काठापासून दूर आहात.',
    'caution': 'सावधान. तुम्ही प्लॅटफॉर्मच्या काठाजवळ येत आहात.',
    'danger': 'धोका! प्लॅटफॉर्मचा काठ खूप जवळ आहे. आत्ता मागे व्हा.',
    'checking': 'गाडीची स्थिती तपासत आहे.',
    'onTime': 'ट्रेन {name} वेळेवर धावत आहे.',
    'late': 'ट्रेन {name} {n} मिनिटे उशिराने धावत आहे.',
    'trainError': 'गाडीची माहिती मिळाली नाही. कृपया पुन्हा प्रयत्न करा.',
    'langSet': 'मराठी निवडली.',
    'dir0': 'सरळ पुढे',
    'dir1': 'पुढे उजवीकडे',
    'dir2': 'उजवीकडे',
    'dir3': 'मागे उजवीकडे',
    'dir4': 'मागे',
    'dir5': 'मागे डावीकडे',
    'dir6': 'डावीकडे',
    'dir7': 'पुढे डावीकडे',
    'am_water': 'पाण्याचा फिल्टर',
    'am_bench': 'बाक',
    'am_food': 'खाण्याचा स्टॉल',
    'am_exit': 'बाहेर जाण्याचे जिने',
    'amenityMsg': '{name}: {m} मीटर, {dir}.',
    'scanning': 'फोटो घेत आहे. फोन स्थिर धरा.',
    'noPhoto': 'फोटो घेतला नाही.',
    'sceneError': 'फोटोचे विश्लेषण करता आले नाही. कृपया पुन्हा प्रयत्न करा. वारंवार होत असल्यास जवळच्या कोणाची मदत घ्या.',
    'sosSent': 'SOS पाठवला आहे. मदत बोलावली जात आहे.',
    'trainNext': 'पुढची ट्रेन: {name}, प्लॅटफॉर्म {p}, {when}.',
    'trainNow': 'आत्ता येत आहे',
    'trainIn': '{m} मिनिटांत',
    'trainNone': 'सध्या ट्रेनची माहिती नाही.',
    'trainErr': 'ट्रेन बोर्डशी जोडले जाऊ शकले नाही.',
    'signIntro': 'फलकावर लिहिले आहे: {text}',
    'signNone': 'काही वाचता आले नाही. फलकाच्या जवळ जाऊन पुन्हा प्रयत्न करा.',
    'signErr': 'फलक वाचता आला नाही. कृपया पुन्हा प्रयत्न करा.',
    'voiceNo': 'मला समजले नाही. कृपया पुन्हा बोला.',
    'voiceUnavail': 'या डिव्हाइसवर आवाजाने कमांड उपलब्ध नाही.',
    'ready':
        'रेलसेतू तयार आहे. आजूबाजूच्या माहितीसाठी कुठेही टॅप करा. सर्व आदेश ऐकण्यासाठी व्हॉइस दाबा आणि सूचना म्हणा.',
    'helpText':
        'रेलसेतू तुम्हाला मदत करतो, पण तुमची काठी किंवा सोबती वापरत राहा. टॅप: आजूबाजूची माहिती. दोनदा टॅप: धोक्याची तपासणी. जास्त वेळ दाबा: पुढच्या गाड्या. वर स्वाइप: पाणी, बाक, जेवण किंवा बाहेर पडण्याचा मार्ग. खाली स्वाइप: पुन्हा सांगा. डावीकडे किंवा उजवीकडे स्वाइप: भाषा बदला. एस ओ एस साठी दोन बोटे एक सेकंद दाबून ठेवा, किंवा फोन तीनदा हलवा. किंवा व्हॉइस दाबून आदेश बोला.',
    'sceneNone': 'तुमच्या आजूबाजूला काही विशेष दिसत नाही.',
    'sceneIntro': 'तुमच्या आजूबाजूला: {items}.',
  },
};

// Names of detected objects: [singular, plural]. Unknown labels are read in English.
const Map<String, Map<String, List<String>>> sceneLabels = {
  'en': {
    'person': ['person', 'people'],
    'bench': ['bench', 'benches'],
    'chair': ['chair', 'chairs'],
    'backpack': ['backpack', 'backpacks'],
    'suitcase': ['suitcase', 'suitcases'],
    'handbag': ['handbag', 'handbags'],
    'bicycle': ['bicycle', 'bicycles'],
    'train': ['train', 'trains'],
    'bottle': ['bottle', 'bottles'],
    'dog': ['dog', 'dogs'],
    'air conditioner': ['air conditioner', 'air conditioners'],
    'ceiling fan': ['ceiling fan', 'ceiling fans'],
    'laptop': ['laptop', 'laptops'],
    'cell phone': ['phone', 'phones'],
    'water filter': ['water filter', 'water filters'],
    'door': ['door', 'doors'],
    'stairs': ['staircase', 'staircases'],
    'exit sign': ['exit sign', 'exit signs'],
    'food stall': ['food stall', 'food stalls'],
    'trash can': ['dustbin', 'dustbins'],
    'pillar': ['pillar', 'pillars'],
    'television': ['television', 'televisions'],
    'clock': ['clock', 'clocks'],
  },
  'hi': {
    'person': ['व्यक्ति', 'लोग'],
    'bench': ['बेंच', 'बेंच'],
    'chair': ['कुर्सी', 'कुर्सियाँ'],
    'backpack': ['बैग', 'बैग'],
    'suitcase': ['सूटकेस', 'सूटकेस'],
    'handbag': ['हैंडबैग', 'हैंडबैग'],
    'bicycle': ['साइकिल', 'साइकिलें'],
    'train': ['ट्रेन', 'ट्रेनें'],
    'bottle': ['बोतल', 'बोतलें'],
    'dog': ['कुत्ता', 'कुत्ते'],
  },
  'mr': {
    'person': ['व्यक्ती', 'लोक'],
    'bench': ['बाक', 'बाक'],
    'chair': ['खुर्ची', 'खुर्च्या'],
    'backpack': ['बॅग', 'बॅग'],
    'suitcase': ['सूटकेस', 'सूटकेस'],
    'handbag': ['हँडबॅग', 'हँडबॅग'],
    'bicycle': ['सायकल', 'सायकली'],
    'train': ['ट्रेन', 'ट्रेन'],
    'bottle': ['बाटली', 'बाटल्या'],
    'dog': ['कुत्रा', 'कुत्रे'],
  },
};

// ---------------------------------------------------------------
// LIVE JOURNEY SIMULATION - demo station layout (not the real plan)
// World is 120 m wide x 70 m tall. Track on top, yellow line at y = 8.
// ---------------------------------------------------------------
const double worldW = 120;
const double worldH = 70;
const double stationEdgeY = 8.0;
const double simSpeed = 6.0; // metres per second in the demo

class Bcn {
  const Bcn(this.id, this.label, this.x, this.y);
  final String id;
  final String label;
  final double x;
  final double y;
}

const List<Bcn> stationBeacons = [
  Bcn('s1', 'Station entrance', 12, 60),
  Bcn('s2', 'Ticket hall', 24, 54),
  Bcn('s3', 'Stairs to bridge', 30, 44),
  Bcn('s4', 'Overbridge west', 48, 40),
  Bcn('s5', 'Overbridge east', 80, 40),
  Bcn('s6', 'Stairs to platform 4', 95, 31),
  Bcn('s7', 'Platform 4 east end', 93, 16),
  Bcn('s8', 'Water filter', 75, 16),
  Bcn('s9', 'Divyangjan zone', 52, 16),
  Bcn('s10', 'Benches', 32, 16),
];

const Map<String, Map<String, String>> journeyText = {
  'en': {
    'welcome':
        'Welcome to {from} station. You are at the main entrance. Tell me where you want to go.',
    'userTrain': 'I want to catch a train to {to}.',
    'trainPlan':
        '{to} is a few stops from {from}. Take the next local. It is on platform 4, in 4 minutes. I will guide you there.',
    'walk1': 'Walk straight through the ticket hall, 15 metres, to the stairs.',
    'stairsUp': 'Stairs ahead. Twelve steps up. Hold the handrail.',
    'bridge': 'You are on the foot overbridge. Walk straight, 65 metres.',
    'stairsDown': 'Turn left. Stairs down, twelve steps. Hold the handrail.',
    'platform':
        'You are on platform 4. The track is ahead. Turn left and walk along the platform. Keep the track on your right.',
    'trainEta': 'Your train arrives in 3 minutes.',
    'userWater': 'I need some water.',
    'waterGo': 'The water filter is 18 metres ahead, along the platform.',
    'edgeFixed': 'Good. You are away from the edge again.',
    'waterHere': 'You have reached the water filter. It is right in front of you.',
    'userDiv': 'Take me to the Divyangjan zone.',
    'divGo': 'The Divyangjan zone is 23 metres ahead. Keep walking straight.',
    'divHere':
        'This is the Divyangjan waiting zone. Wait here to board the Divyangjan coach.',
    'userBench': 'Where can I sit down?',
    'benchGo': 'Benches are 20 metres ahead.',
    'benchHere':
        'You have reached the benches. You can sit down. I will tell you when your train arrives.',
    'trainArriving':
        'Your Churchgate slow local is arriving on platform 4. Stay behind the yellow line.',
    'board':
        'The train has stopped. The doors are opening. Walk straight ahead slowly. Mind the gap between the platform and the train. Hold the handrail and step in.',
    'onTrain':
        'You are on the train. Please find a seat or hold the handrail. I will tell you before {to} arrives.',
    'alight':
        'Next stop is {to}. Please get ready. The train has stopped at {to}. Mind the gap and step out carefully.',
    'nextStop': 'Next stop is {stop}. Your stop is {to}, so stay on the train.',
    'end': 'Journey complete. Safe travels.',
  },
  'hi': {
    'welcome':
        '{from} स्टेशन में आपका स्वागत है। आप मुख्य प्रवेश द्वार पर हैं। बताइए, आपको कहाँ जाना है?',
    'userTrain': 'मुझे {to} की ट्रेन पकड़नी है।',
    'trainPlan':
        '{to} {from} से कुछ स्टेशन आगे है। अगली लोकल लें। वह प्लेटफ़ॉर्म 4 पर 4 मिनट में आएगी। मैं आपको वहाँ ले चलता हूँ।',
    'walk1': 'टिकट हॉल से सीधे 15 मीटर चलिए, सीढ़ियों तक।',
    'stairsUp': 'आगे सीढ़ियाँ हैं। बारह सीढ़ियाँ ऊपर। रेलिंग पकड़कर चलिए।',
    'bridge': 'आप पैदल ऊपरी पुल पर हैं। सीधे 65 मीटर चलिए।',
    'stairsDown': 'बाएँ मुड़िए। नीचे की सीढ़ियाँ, बारह सीढ़ियाँ। रेलिंग पकड़िए।',
    'platform':
        'आप प्लेटफ़ॉर्म 4 पर हैं। सामने पटरी है। बाएँ मुड़कर प्लेटफ़ॉर्म पर चलिए। पटरी आपके दाईं ओर रहेगी।',
    'trainEta': 'आपकी ट्रेन 3 मिनट में आएगी।',
    'userWater': 'मुझे पानी पीना है।',
    'waterGo': 'पानी का फ़िल्टर 18 मीटर आगे है, प्लेटफ़ॉर्म पर सीधे।',
    'edgeFixed': 'ठीक है। आप फिर से किनारे से दूर हैं।',
    'waterHere': 'आप पानी के फ़िल्टर तक पहुँच गए हैं। वह ठीक आपके सामने है।',
    'userDiv': 'मुझे दिव्यांगजन क्षेत्र तक ले चलो।',
    'divGo': 'दिव्यांगजन क्षेत्र 23 मीटर आगे है। सीधे चलते रहिए।',
    'divHere':
        'यह दिव्यांगजन प्रतीक्षा क्षेत्र है। दिव्यांगजन डिब्बे में चढ़ने के लिए यहीं रुकिए।',
    'userBench': 'मैं कहाँ बैठ सकता हूँ?',
    'benchGo': 'बेंच 20 मीटर आगे हैं।',
    'benchHere':
        'आप बेंच तक पहुँच गए हैं। आप बैठ सकते हैं। ट्रेन आने पर मैं बताऊँगा।',
    'trainArriving':
        'आपकी चर्चगेट धीमी लोकल प्लेटफ़ॉर्म 4 पर आ रही है। पीली रेखा के पीछे रहिए।',
    'board':
        'ट्रेन रुक गई है। दरवाज़े खुल रहे हैं। धीरे-धीरे सीधे चलिए। प्लेटफ़ॉर्म और ट्रेन के बीच की खाली जगह का ध्यान रखिए। हैंडरेल पकड़कर अंदर चढ़िए।',
    'onTrain':
        'आप ट्रेन में हैं। कृपया सीट ढूँढिए या हैंडरेल पकड़िए। {to} आने से पहले मैं बताऊँगा।',
    'alight':
        'अगला स्टेशन {to} है। कृपया तैयार हो जाइए। ट्रेन {to} पर रुक गई है। खाली जगह का ध्यान रखकर सावधानी से उतरिए।',
    'nextStop': 'अगला स्टेशन {stop} है। आपका स्टेशन {to} है, इसलिए ट्रेन में बैठे रहें।',
    'end': 'यात्रा पूरी हुई। सुरक्षित यात्रा!',
  },
  'mr': {
    'welcome':
        '{from} स्थानकात आपले स्वागत आहे. तुम्ही मुख्य प्रवेशद्वारावर आहात. कुठे जायचे आहे ते सांगा.',
    'userTrain': 'मला {to} ची ट्रेन पकडायची आहे.',
    'trainPlan':
        '{to} {from} पासून काही स्थानके पुढे आहे. पुढची लोकल घ्या. ती प्लॅटफॉर्म 4 वर 4 मिनिटांत येईल. मी तुम्हाला तिथे घेऊन जातो.',
    'walk1': 'तिकीट हॉलमधून सरळ 15 मीटर चाला, जिन्यापर्यंत.',
    'stairsUp': 'पुढे जिना आहे. बारा पायऱ्या वर. कठड्याला धरा.',
    'bridge': 'तुम्ही पादचारी पुलावर आहात. सरळ 65 मीटर चाला.',
    'stairsDown': 'डावीकडे वळा. खाली जिना, बारा पायऱ्या. कठड्याला धरा.',
    'platform':
        'तुम्ही प्लॅटफॉर्म 4 वर आहात. समोर रुळ आहे. डावीकडे वळून प्लॅटफॉर्मवर चाला. रुळ तुमच्या उजव्या बाजूला राहील.',
    'trainEta': 'तुमची गाडी 3 मिनिटांत येईल.',
    'userWater': 'मला पाणी प्यायचे आहे.',
    'waterGo': 'पाण्याचा फिल्टर 18 मीटर पुढे आहे, प्लॅटफॉर्मवर सरळ.',
    'edgeFixed': 'ठीक आहे. तुम्ही पुन्हा किनाऱ्यापासून दूर आहात.',
    'waterHere': 'तुम्ही पाण्याच्या फिल्टरजवळ पोहोचला आहात. तो अगदी तुमच्या समोर आहे.',
    'userDiv': 'मला दिव्यांगजन विभागाकडे घेऊन चला.',
    'divGo': 'दिव्यांगजन विभाग 23 मीटर पुढे आहे. सरळ चालत राहा.',
    'divHere':
        'हा दिव्यांगजन प्रतीक्षा विभाग आहे. दिव्यांगजन डब्यात चढण्यासाठी इथेच थांबा.',
    'userBench': 'मला कुठे बसता येईल?',
    'benchGo': 'बाक 20 मीटर पुढे आहेत.',
    'benchHere':
        'तुम्ही बाकांजवळ पोहोचला आहात. तुम्ही बसू शकता. गाडी आली की मी सांगेन.',
    'trainArriving':
        'तुमची चर्चगेट स्लो लोकल प्लॅटफॉर्म 4 वर येत आहे. पिवळ्या रेषेच्या मागे थांबा.',
    'board':
        'गाडी थांबली आहे. दरवाजे उघडत आहेत. हळू हळू सरळ चाला. प्लॅटफॉर्म आणि गाडीमधील फटीकडे लक्ष द्या. हँडरेल धरून आत चढा.',
    'onTrain':
        'तुम्ही गाडीत आहात. कृपया जागा शोधा किंवा हँडरेल धरा. {to} येण्यापूर्वी मी सांगेन.',
    'alight':
        'पुढचे स्टेशन {to} आहे. कृपया तयार व्हा. गाडी {to} येथे थांबली आहे. फटीकडे लक्ष देऊन काळजीपूर्वक उतरा.',
    'nextStop': 'पुढील स्थानक {stop} आहे. तुमचे स्थानक {to} आहे, त्यामुळे गाडीत थांबा.',
    'end': 'प्रवास पूर्ण झाला. सुरक्षित प्रवास!',
  },
};

// ---------------------------------------------------------------
// Sound cues (earcons): short tones so a blind user can tell safe /
// caution / danger / SOS apart without any speech.  [frequency Hz, ms]
// (0 Hz = silence)
// ---------------------------------------------------------------
const Map<String, List<List<num>>> earconNotes = {
  'safe': [[660, 110]],
  'caution': [[880, 120], [0, 90], [880, 120]],
  'danger': [
    [1400, 140], [0, 50], [1400, 140], [0, 50], [1400, 140], [0, 50], [1400, 140]
  ],
  'sos': [[900, 250], [1250, 250], [900, 250], [1250, 250]],
  'ok': [[523, 90], [784, 120]],
  'error': [[300, 260]],
  'listen': [[700, 80], [1000, 80]],
};

Uint8List makeWav(List<List<num>> notes) {
  const rate = 22050;
  final samples = <int>[];
  for (final n in notes) {
    final f = n[0].toDouble();
    final ms = n[1].toInt();
    final count = rate * ms ~/ 1000;
    for (var i = 0; i < count; i++) {
      final env = math.min(1.0, math.min(i, count - i) / (rate * 0.01));
      final v = f == 0 ? 0.0 : math.sin(2 * math.pi * f * i / rate) * 0.5 * env;
      samples.add((v * 32767).round());
    }
  }
  final data = ByteData(44 + samples.length * 2);
  void put(int o, String t) {
    for (var i = 0; i < t.length; i++) {
      data.setUint8(o + i, t.codeUnitAt(i));
    }
  }

  put(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  put(8, 'WAVE');
  put(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  put(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(44 + i * 2, samples[i], Endian.little);
  }
  return data.buffer.asUint8List();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
    firebaseOk = true;
  } catch (_) {
    firebaseOk = false;
  }
  runApp(const RailSetuApp());
}

class RailSetuApp extends StatelessWidget {
  const RailSetuApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RailSetu',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorSchemeSeed: const Color(0xFF2563EB),
        scaffoldBackgroundColor: const Color(0xFF10151C),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: Color(0xFF141B26),
        ),
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  final FlutterTts _tts = FlutterTts();
  final ImagePicker _picker = ImagePicker();
  final TextEditingController _trainCtrl =
      TextEditingController(text: trainNumber);

  String _lang = 'en';
  String _caption = 'Drag the dot toward the platform edge.';
  bool _gestureMode = true; // starts in the voice-first User mode
  Color _gestureBg = const Color(0xFF10151C);
  int _dangerStep = 0; // gesture mode: cycles safe -> caution -> danger
  int _amenityStep = 0; // gesture mode: cycles through the amenities
  String _lastSpoken = '';

  // Position of the user on the platform map (0..1)
  double _ux = 0.5;
  double _uy = 0.92;
  int _level = 0; // 0 safe, 1 caution, 2 danger
  String? _selected; // amenity currently being guided to
  bool _walking = false;

  // Train card
  bool _demoData = true;
  bool _demoDelayed = false;
  String _trainName = '';
  int? _trainDelay;
  bool _trainFailed = false;

  final List<String> _logs = [];

  // ---- admin dashboard link ----
  String _userId =
      'user-${math.Random().nextInt(0xFFFFFF).toRadixString(16)}';

  // ---- sign-in / account ----
  SharedPreferences? _prefs;
  String _stage = 'loading';
  String _bootNext = 'language';
  String _formError = '';
  bool _onboarded = false;
  String _station = 'Borivali';
  String _dest = 'Malad';
  // Battery and connection watch
  final Battery _battery = Battery();
  Timer? _healthTimer;
  int _healthTick = 0;
  int _netFails = 0;
  bool _netDown = false;
  bool _batLowSaid = false;
  bool _batCritSaid = false;
  bool _sending = false;
  ConfirmationResult? _webConfirm;
  String _verificationId = '';
  String _name = '';
  String _phone = '';
  String _ecName = '';
  String _ecPhone = '';
  String _pin = '';
  final TextEditingController _pinCtrl = TextEditingController();
  final TextEditingController _phoneCtrl = TextEditingController();
  final TextEditingController _otpCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _ecNameCtrl = TextEditingController();
  final TextEditingController _ecPhoneCtrl = TextEditingController();
  Timer? _beat;
  Timer? _sosTimer;
  final Set<int> _pointers = {};
  DateTime _lastEdgeAlert = DateTime.fromMillisecondsSinceEpoch(0);

  // ---- voice commands and shake-to-SOS ----
  final SpeechToText _speech = SpeechToText();
  bool _listening = false;
  bool _shakeSos = true;
  StreamSubscription? _shakeSub;
  final List<DateTime> _shakes = [];
  DateTime _lastShakeSos = DateTime.fromMillisecondsSinceEpoch(0);

  // ---- app tabs: 0 Journey, 1 Assist, 2 Settings ----
  int _tab = 0;
  late final AnimationController _pulseCtrl = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1800))
    ..repeat();

  // ---- voice ----
  final AudioPlayer _player = AudioPlayer();
  bool _neural = true; // natural voice from the photo server
  Completer<void>? _pending;
  List<Map<String, String>> _voices = [];
  final Map<String, String> _voiceName = {};
  double _rate = 0.45;
  double _pitch = 1.0;
  String _connStatus = '';
  final AudioPlayer _sfx = AudioPlayer(); // sound cues, separate from speech
  final Map<String, Uint8List> _tones = {};
  bool _sounds = true;
  bool _highContrast = false;

  // ---- live journey simulation ----
  bool _simRunning = false;
  int _simRun = 0;
  bool _jActive = false; // true while the journey position is the live one
  double _jx = 12;
  double _jy = 60;
  double _jHeading = -math.pi / 4;
  String _jStatus = 'Ready';
  String _jBubble = '';
  String _jNearId = '';
  String _jNearLabel = '';
  int _jRssi = 0;
  String _jTarget = '';
  List<Offset> _jPath = const [];
  double _trainX = -80;

  @override
  void initState() {
    super.initState();
    _start();
    _beat = Timer.periodic(const Duration(seconds: 3), (_) => _sendPosition());
    _sendPosition();
    _startShake();
    _startHealthWatch();
  }

  Future<void> _initTts() async {
    await _tts.setSpeechRate(_rate);
    if (!kIsWeb && Platform.isIOS) {
      // Without this, the iPhone silent switch mutes all speech.
      await _tts.setSharedInstance(true);
      await _tts.setIosAudioCategory(
        IosTextToSpeechAudioCategory.playback,
        [IosTextToSpeechAudioCategoryOptions.defaultToSpeaker],
      );
    }
    _loadVoices();
    Future.delayed(const Duration(seconds: 2), _loadVoices);
  }

  Future<void> _start() async {
    await _initTts();
    await _boot();
  }

  // ====================== SIGN-IN / ONBOARDING FLOW ======================
  String _ot(String key) => onboardText[_lang]![key]!;

  String _spaced(String digits) => digits.split('').join(' ');

  Future<void> _boot() async {
    try {
      final p = await SharedPreferences.getInstance();
      _prefs = p;
      _userId = p.getString('uid') ?? _userId;
      if (p.getBool('onboarded') ?? false) {
        _name = p.getString('name') ?? '';
        _phone = p.getString('phone') ?? '';
        _ecName = p.getString('ecName') ?? '';
        _ecPhone = p.getString('ecPhone') ?? '';
        _pin = p.getString('pin') ?? '';
        _lang = p.getString('lang') ?? 'en';
        _station = p.getString('station') ?? 'Borivali';
        _bootNext = 'home';
      }
    } catch (_) {}
    if (!mounted) return;
    if (kIsWeb) {
      // Browsers only allow sound after the first touch.
      setState(() => _stage = 'tap');
    } else {
      _enterStage(_bootNext);
    }
  }

  Future<void> _savePrefs() async {
    final p = _prefs;
    if (p == null) return;
    try {
      await p.setString('uid', _userId);
      await p.setBool('onboarded', _onboarded);
      await p.setString('name', _name);
      await p.setString('phone', _phone);
      await p.setString('ecName', _ecName);
      await p.setString('ecPhone', _ecPhone);
      await p.setString('lang', _lang);
      await p.setString('pin', _pin);
      await p.setString('station', _station);
    } catch (_) {}
  }

  void _enterStage(String st) {
    if (!mounted) return;
    setState(() {
      _stage = st;
      _formError = '';
    });
    _speakStage();
  }

  Future<void> _speakStage() async {
    switch (_stage) {
      case 'language':
        final keep = _lang;
        for (final code in langOrder) {
          if (_stage != 'language') return;
          _lang = code;
          await _speak(languageInvite[code]!);
        }
        if (_stage == 'language') _lang = keep;
        break;
      case 'phone':
        _speak(_ot('phonePrompt'));
        break;
      case 'otp':
        _speak('${_ot('otpPrompt').replaceAll('{phone}', _spaced(_phoneCtrl.text))} ${_ot('otpDemo')}');
        break;
      case 'profile':
        _speak(_ot('namePrompt'));
        break;
      case 'contact':
        _speak(_ot('contactPrompt'));
        break;
      case 'station':
        _speak(_ot('stationPrompt'));
        break;
      case 'consent':
        _speak('${_ot('consentPrompt')} ${_ot('pinAsk')}');
        break;
      case 'home':
        _speak(_name.isEmpty
            ? strings[_lang]!['ready']!
            : '${_ot('back').replaceAll('{name}', _name)} ${strings[_lang]!['ready']!}');
        break;
    }
  }

  void _formFail(String msg) {
    setState(() => _formError = msg);
    _earcon('error');
    _vibrate(1);
    _speak(msg);
  }

  void _chooseLanguage(String code) {
    _lang = code;
    _earcon('ok');
    _enterStage('phone');
  }

  Future<void> _submitPhone() async {
    if (_sending) return;
    final d = _phoneCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (!RegExp(r'^[6-9]\d{9}$').hasMatch(d)) {
      _formFail(_ot('phoneBad'));
      return;
    }
    _phoneCtrl.text = d;
    _otpCtrl.clear();
    if (!firebaseOk) {
      _formFail(_ot('noService'));
      return;
    }
    setState(() {
      _sending = true;
      _formError = '';
    });
    _speak(_ot('smsSending'));
    final done = Completer<bool>();
    try {
      final auth = FirebaseAuth.instance;
      if (kIsWeb) {
        _webConfirm = await auth.signInWithPhoneNumber('+91$d');
        done.complete(true);
      } else {
        await auth.verifyPhoneNumber(
          phoneNumber: '+91$d',
          timeout: const Duration(seconds: 60),
          verificationCompleted: (cred) async {
            // Android may read the SMS by itself.
            try {
              final r = await auth.signInWithCredential(cred);
              _finishSignIn(r.user?.uid);
            } catch (_) {}
          },
          verificationFailed: (e) {
            if (!done.isCompleted) {
              _smsFailed(e.code);
              done.complete(false);
            }
          },
          codeSent: (id, token) {
            _verificationId = id;
            if (!done.isCompleted) done.complete(true);
          },
          codeAutoRetrievalTimeout: (id) {
            _verificationId = id;
          },
        );
      }
    } on FirebaseAuthException catch (e) {
      if (!done.isCompleted) {
        _smsFailed(e.code);
        done.complete(false);
      }
    } catch (e) {
      if (!done.isCompleted) {
        _smsFailed(e.toString().length > 120 ? e.toString().substring(0, 120) : e.toString());
        done.complete(false);
      }
    }
    final ok = await done.future;
    if (mounted) setState(() => _sending = false);
    if (ok && _stage == 'phone') {
      _earcon('ok');
      _enterStage('otp');
    }
  }

  void _smsFailed(String code) {
    if (!mounted) return;
    setState(() => _sending = false);
    final base = code == 'too-many-requests' ? _ot('smsBusy') : (code == 'invalid-phone-number' ? _ot('phoneBad') : _ot('smsFail'));
    setState(() => _formError = '$base\n[$code]');
    _earcon('error');
    _speak(base);
  }

  Future<void> _verifyOtp() async {
    if (_sending) return;
    final c = _otpCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (c.length != 6) {
      _formFail(_ot('otpBad'));
      return;
    }
    setState(() => _sending = true);
    try {
      UserCredential r;
      if (kIsWeb) {
        r = await _webConfirm!.confirm(c);
      } else {
        final cred = PhoneAuthProvider.credential(
            verificationId: _verificationId, smsCode: c);
        r = await FirebaseAuth.instance.signInWithCredential(cred);
      }
      if (mounted) setState(() => _sending = false);
      _finishSignIn(r.user?.uid);
    } catch (_) {
      if (mounted) setState(() => _sending = false);
      _formFail(_ot('otpBad'));
    }
  }

  void _finishSignIn(String? uid) {
    if (!mounted || _stage == 'home') return;
    _phone = _phoneCtrl.text;
    // The dashboard sees only this random id, never the phone number.
    if (uid != null && uid.length >= 6) {
      _userId = 'user-${uid.substring(0, 6)}';
    }
    _earcon('ok');
    _vibrate(0);
    _speak(_ot('otpOk'));
    _savePrefs();
    _enterStage(_name.isEmpty ? 'profile' : (_onboarded ? 'home' : 'consent'));
  }

  void _submitName() {
    final n = _nameCtrl.text.trim();
    if (n.length < 2) {
      _formFail(_ot('nameBad'));
      return;
    }
    _name = n;
    _earcon('ok');
    _enterStage('contact');
  }

  void _submitContact({bool skip = false}) {
    if (skip) {
      _ecName = '';
      _ecPhone = '';
    } else {
      final d = _ecPhoneCtrl.text.replaceAll(RegExp(r'\D'), '');
      if (d.isNotEmpty && !RegExp(r'^[6-9]\d{9}$').hasMatch(d)) {
        _formFail(_ot('contactBad'));
        return;
      }
      _ecName = _ecNameCtrl.text.trim();
      _ecPhone = d;
    }
    _earcon('ok');
    _enterStage('station');
  }

  void _submitStation() {
    _earcon('ok');
    _savePrefs();
    _enterStage(_onboarded ? 'home' : 'consent');
  }

  void _agreeConsent() {
    final pin = _pinCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (pin.length != 4) {
      _formFail(_ot('pinBad'));
      return;
    }
    _pin = pin;
    _onboarded = true;
    _savePrefs();
    _earcon('ok');
    _sendEvent('language', 'language_changed', 'signed in, language $_lang');
    setState(() => _stage = 'home');
    _speak('${_ot('done').replaceAll('{name}', _name)} ${_mt('safety')}');
  }

  Future<void> _signOut() async {
    _stopJourney();
    try {
      if (firebaseOk) await FirebaseAuth.instance.signOut();
    } catch (_) {}
    try {
      await _prefs?.clear();
    } catch (_) {}
    _onboarded = false;
    _name = '';
    _phone = '';
    _ecName = '';
    _ecPhone = '';
    _pin = '';
    _pinCtrl.clear();
    _phoneCtrl.clear();
    _otpCtrl.clear();
    _nameCtrl.clear();
    _ecNameCtrl.clear();
    _ecPhoneCtrl.clear();
    _userId = 'user-${math.Random().nextInt(0xFFFFFF).toRadixString(16)}';
    _gestureMode = true;
    _tab = 0;
    _enterStage('language');
  }

  // Listens once and hands the words to the caller (used to dictate fields).
  Future<void> _listenOnce(void Function(String words) onWords) =>
      _listenWith(onWords);

  Future<void> _dictate(TextEditingController c,
      {bool digits = false, int maxLen = 10}) async {
    await _listenOnce((words) {
      var w = words.trim();
      if (w.isEmpty) {
        _speak(strings[_lang]!['voiceNo']!);
        return;
      }
      if (digits) {
        const m = {
          'zero': '0', 'oh': '0', 'one': '1', 'two': '2', 'to': '2',
          'too': '2', 'three': '3', 'four': '4', 'for': '4', 'five': '5',
          'six': '6', 'seven': '7', 'eight': '8', 'ate': '8', 'nine': '9',
        };
        w = w
            .toLowerCase()
            .split(RegExp(r'\s+'))
            .map((x) => m[x] ?? x)
            .join('')
            .replaceAll(RegExp(r'\D'), '');
        if (w.length > maxLen) w = w.substring(0, maxLen);
      }
      setState(() => c.text = w);
      _speak(_ot('said').replaceAll('{text}', digits ? _spaced(w) : w));
    });
  }

  // ====================== STATIONS, NEWS, AUTO PHOTO ======================
  String _sn(String s) => _lang == 'en' ? s : (stationNative[s] ?? s);

  String _mt(String key) => miscText[_lang]![key]!;

  // Stations named in a sentence, in the order they were said.
  List<String> _stationsIn(String w) {
    final hits = <MapEntry<int, String>>[];
    final seen = <String>{};
    void look(String needle, String station) {
      final i = w.indexOf(needle.toLowerCase());
      if (i >= 0 && seen.add(station)) hits.add(MapEntry(i, station));
    }

    stationNative.forEach((en, native) {
      look(en, en);
      look(native, en);
    });
    stationAlias.forEach((alias, station) => look(alias, station));
    hits.sort((a, b) => a.key.compareTo(b.key));
    return hits.map((e) => e.value).toList();
  }

  Future<void> _planTrip(String w, List<String> st) async {
    if (st.length >= 2) {
      _station = st[0];
      _dest = st[1];
    } else if (st.length == 1) {
      final saysHere = _has(w, ['i am at', "i'm at", 'i am in', 'standing at', 'currently at', 'मैं ', 'मी ']) &&
          !_has(w, [' to ', 'go ', 'take me', 'जाना', 'जायचे', 'ट्रेन', 'train']);
      if (saysHere) {
        setState(() => _station = st[0]);
        _savePrefs();
        _speak(_mt('here').replaceAll('{s}', _sn(st[0])));
        return;
      }
      if (st[0] == _station) {
        _speak(_mt('same').replaceAll('{s}', _sn(st[0])));
        return;
      }
      _dest = st[0];
    }
    _savePrefs();
    if (_simRunning) {
      // A journey is already playing: stop it and start the new one.
      _stopJourney();
      await Future.delayed(const Duration(milliseconds: 400));
    }
    if (!mounted) return;
    setState(() => _tab = 0);
    _runJourney();
  }

  Future<void> _readNews(String words) async {
    _speak(_mt('newsWait'));
    String msg;
    try {
      final q = words
          .replaceAll(RegExp(r'\b(news|tell|me|the|about|what|is|today|please|any|update|updates)\b'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      final uri = Uri.parse('$describeUrl/news').replace(
          queryParameters: {'lang': _lang, 'q': q.length > 80 ? '' : q});
      final res = await http.get(uri).timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final d = jsonDecode(res.body) as Map<String, dynamic>;
      final items = (d['items'] as List).map((e) => e.toString()).toList();
      if (items.isEmpty) {
        msg = _mt('newsNone');
      } else {
        final b = StringBuffer(_mt('newsIntro'));
        for (var i = 0; i < items.length && i < 4; i++) {
          b.write(' ${i + 1}. ${items[i]}.');
        }
        msg = b.toString();
        _sendEvent('train_info', 'news_read', items.first);
      }
    } catch (_) {
      // Server or internet not reachable: say so, then read clearly labelled
      // SAMPLE headlines so the demo still works. These are not real news.
      msg = '${_mt('newsErr')} Here are sample headlines for the demo, not real news. '
          '1. Western Line local trains are running as per the timetable. '
          '2. Station staff remind passengers to stay behind the yellow line. '
          '3. Divyangjan coaches are available at the front of the platform.';
    }
    if (!mounted) return;
    _log(msg);
    _speak(msg);
  }

  // Asks the helper for the PIN before opening settings or developer view.
  Future<bool> _askPin() async {
    if (_pin.isEmpty) return true;
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Helper PIN'),
        content: TextField(
          controller: c,
          autofocus: true,
          obscureText: true,
          keyboardType: TextInputType.number,
          inputFormatters: [
            FilteringTextInputFormatter.digitsOnly,
            LengthLimitingTextInputFormatter(4),
          ],
          decoration: const InputDecoration(labelText: '4 digit PIN'),
          onSubmitted: (v) => Navigator.pop(ctx, v == _pin),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, c.text == _pin),
              child: const Text('Open')),
        ],
      ),
    );
    c.dispose();
    if (ok != true) {
      _earcon('error');
      _speak('Wrong PIN.');
    }
    return ok == true;
  }

  Future<void> _openDeveloper() async {
    if (pinProtectsDeveloperView && !await _askPin()) return;
    if (mounted) setState(() => _gestureMode = false);
  }

  // Takes the photo by itself: no camera screen, no shutter button.
  Future<Uint8List?> _autoPhoto() async {
    CameraController? cam;
    bool popped = false;
    bool shown = false;
    try {
      final cams = await availableCameras();
      if (cams.isEmpty) throw Exception('no camera');
      final back = cams.firstWhere(
          (c) => c.lensDirection == CameraLensDirection.back,
          orElse: () => cams.first);
      final c = CameraController(back, ResolutionPreset.medium, enableAudio: false);
      cam = c;
      await c.initialize();
      try {
        await c.setFlashMode(FlashMode.off);
      } catch (_) {}
      final shootNow = Completer<void>();
      if (mounted) {
        shown = true;
        // Live preview with a "Take photo now" button. If nobody presses it,
        // the photo is taken by itself after a short countdown.
        showDialog<void>(
          context: context,
          barrierDismissible: true,
          builder: (ctx) => AlertDialog(
            content: SizedBox(
                width: 320, height: 240, child: CameraPreview(c)),
            actions: [
              TextButton(
                  onPressed: () {
                    if (!shootNow.isCompleted) shootNow.complete();
                  },
                  child: const Text('Take photo now')),
            ],
          ),
        ).then((_) {
          popped = true;
          if (!shootNow.isCompleted) shootNow.complete();
        });
      }
      await Future.any<void>(
          [Future.delayed(const Duration(milliseconds: 3500)), shootNow.future]);
      final f = await c.takePicture();
      final bytes = await f.readAsBytes();
      if (!popped && mounted) {
        popped = true;
        Navigator.of(context).pop();
      }
      _earcon('ok');
      _vibrate(0);
      return bytes;
    } catch (_) {
      if (shown && !popped && mounted) {
        try {
          Navigator.of(context).pop();
          popped = true;
        } catch (_) {}
      }
      // Camera not allowed or not found: fall back to the normal camera screen.
      try {
        final shot = await _picker.pickImage(
            source: ImageSource.camera, maxWidth: 1280, imageQuality: 85);
        return shot == null ? null : await shot.readAsBytes();
      } catch (_) {
        return null;
      }
    } finally {
      try {
        await cam?.dispose();
      } catch (_) {}
    }
  }

  // ---------- onboarding screens (bright, modern) ----------
  static const Color _brand = Color(0xFF1A56DB);
  static const Color _ink = Color(0xFF111827);
  static const Color _muted = Color(0xFF6B7280);

  Widget _bigButton(String label, IconData icon, VoidCallback onPressed,
      {bool tonal = false, Color? color}) {
    final style = FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(58),
      backgroundColor: tonal ? const Color(0xFFE8EEFC) : (color ?? _brand),
      foregroundColor: tonal ? _brand : Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      textStyle: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
    );
    return FilledButton.icon(
        style: style, onPressed: onPressed, icon: Icon(icon), label: Text(label));
  }

  InputDecoration _field(String label, {String? prefix}) => InputDecoration(
        labelText: label,
        prefixText: prefix,
        filled: true,
        fillColor: const Color(0xFFF3F5F9),
        contentPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(color: _brand, width: 2),
        ),
      );

  Widget _onboardFrame(String title, int step, List<Widget> children,
      {String? subtitle}) {
    return Column(
      children: [
        // Brand header
        Container(
          width: double.infinity,
          padding: EdgeInsets.fromLTRB(
              24, MediaQuery.of(context).padding.top + 20, 24, 28),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              colors: [Color(0xFF1A56DB), Color(0xFF3B82F6)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(32)),
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.white.withOpacity(0.2),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child:
                        const Icon(Icons.train, size: 28, color: Colors.white),
                  ),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('RailSetu',
                            style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                color: Colors.white)),
                        Text('Your companion on the platform',
                            style:
                                TextStyle(fontSize: 13, color: Colors.white70)),
                      ],
                    ),
                  ),
                  Text('$step / 7',
                      style: const TextStyle(
                          color: Colors.white, fontWeight: FontWeight.w600)),
                ],
              ),
            ),
          ),
        ),
        Expanded(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: step / 7,
                        minHeight: 6,
                        backgroundColor: const Color(0xFFE5E9F2),
                        color: _brand,
                      ),
                    ),
                    const SizedBox(height: 24),
                    Semantics(
                      header: true,
                      child: Text(title,
                          style: const TextStyle(
                              fontSize: 28,
                              fontWeight: FontWeight.bold,
                              color: _ink)),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 8),
                      Text(subtitle,
                          style: const TextStyle(
                              fontSize: 16, color: _muted, height: 1.4)),
                    ],
                    const SizedBox(height: 22),
                    ...children,
                    if (_formError.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Semantics(
                          liveRegion: true,
                          child: Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: const Color(0xFFFDECEC),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Text(_formError,
                                style: const TextStyle(
                                    color: Color(0xFFB42318), fontSize: 15)),
                          ),
                        ),
                      ),
                    const SizedBox(height: 12),
                    TextButton.icon(
                      onPressed: _speakStage,
                      icon: const Icon(Icons.volume_up, color: _brand),
                      label: const Text('Hear instructions again',
                          style: TextStyle(color: _brand)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildOnboarding() {
    Widget screen;
    switch (_stage) {
      case 'tap':
        screen = GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _enterStage(_bootNext),
          child: Semantics(
            button: true,
            label: 'RailSetu. Double tap to start.',
            excludeSemantics: true,
            onTap: () => _enterStage(_bootNext),
            child: SizedBox.expand(
              child: Container(
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    colors: [Color(0xFF1A56DB), Color(0xFF3B82F6)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                ),
                child: const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.train, size: 96, color: Colors.white),
                      SizedBox(height: 12),
                      Text('RailSetu',
                          style: TextStyle(
                              fontSize: 44,
                              fontWeight: FontWeight.bold,
                              color: Colors.white)),
                      SizedBox(height: 8),
                      Text('Your companion on the platform',
                          style: TextStyle(fontSize: 18, color: Colors.white70)),
                      SizedBox(height: 40),
                      Text('Tap anywhere to start',
                          style: TextStyle(fontSize: 22, color: Colors.white)),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        break;
      case 'language':
        screen = _onboardFrame('Choose your language', 1, [
          _bigButton('English', Icons.language, () => _chooseLanguage('en')),
          const SizedBox(height: 14),
          _bigButton('हिंदी', Icons.language, () => _chooseLanguage('hi')),
          const SizedBox(height: 14),
          _bigButton('मराठी', Icons.language, () => _chooseLanguage('mr')),
        ],
            subtitle:
                'This set-up is done once, by a helper or family member. After that, the app is fully voice and touch.');
        break;
      case 'phone':
        screen = _onboardFrame('Your mobile number', 2, [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F5F9),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: const Text('+91',
                    style: TextStyle(fontSize: 22, color: _ink)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextField(
                  controller: _phoneCtrl,
                  keyboardType: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  style: const TextStyle(
                      fontSize: 22, letterSpacing: 2, color: _ink),
                  decoration: _field('Mobile number'),
                  onSubmitted: (_) => _submitPhone(),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _bigButton(_listening ? 'Listening...' : 'Say the number',
              _listening ? Icons.mic : Icons.mic_none,
              () => _dictate(_phoneCtrl, digits: true),
              tonal: true),
          const SizedBox(height: 12),
          _bigButton(_sending ? 'Sending...' : 'Send code', Icons.sms,
              _submitPhone),
        ], subtitle: 'We will send you a 6 digit code by SMS.');
        break;
      case 'otp':
        screen = _onboardFrame('Enter the code', 3, [
          TextField(
            controller: _otpCtrl,
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            textAlign: TextAlign.center,
            style: const TextStyle(
                fontSize: 30, letterSpacing: 10, color: _ink),
            decoration: _field('6 digit code'),
            onSubmitted: (_) => _verifyOtp(),
          ),
          const SizedBox(height: 14),
          _bigButton(_listening ? 'Listening...' : 'Say the code',
              _listening ? Icons.mic : Icons.mic_none,
              () => _dictate(_otpCtrl, digits: true, maxLen: 6),
              tonal: true),
          const SizedBox(height: 12),
          _bigButton(_sending ? 'Checking...' : 'Verify and continue',
              Icons.lock_open, _verifyOtp),
          const SizedBox(height: 4),
          TextButton(
            onPressed: () => _enterStage('phone'),
            child: const Text('Change number'),
          ),
        ], subtitle: 'Sent to +91 ${_phoneCtrl.text}');
        break;
      case 'profile':
        screen = _onboardFrame('What is your name?', 4, [
          TextField(
            controller: _nameCtrl,
            textCapitalization: TextCapitalization.words,
            style: const TextStyle(fontSize: 22, color: _ink),
            decoration: _field('Full name'),
            onSubmitted: (_) => _submitName(),
          ),
          const SizedBox(height: 14),
          _bigButton(_listening ? 'Listening...' : 'Say my name',
              _listening ? Icons.mic : Icons.mic_none,
              () => _dictate(_nameCtrl, maxLen: 40),
              tonal: true),
          const SizedBox(height: 12),
          _bigButton('Continue', Icons.arrow_forward, _submitName),
        ]);
        break;
      case 'contact':
        screen = _onboardFrame('Emergency contact', 5, [
          TextField(
            controller: _ecNameCtrl,
            textCapitalization: TextCapitalization.words,
            style: const TextStyle(fontSize: 20, color: _ink),
            decoration: _field('Contact name'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _ecPhoneCtrl,
            keyboardType: TextInputType.phone,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(10),
            ],
            style: const TextStyle(fontSize: 20, letterSpacing: 2, color: _ink),
            decoration: _field('Contact mobile number', prefix: '+91 '),
          ),
          const SizedBox(height: 16),
          _bigButton('Save and continue', Icons.check, () => _submitContact()),
          const SizedBox(height: 10),
          _bigButton('Skip for now', Icons.skip_next,
              () => _submitContact(skip: true),
              tonal: true),
        ],
            subtitle:
                'Someone to reach if help is needed. These details stay on this phone.');
        break;
      case 'station':
        screen = _onboardFrame('Your usual station', 6, [
          DropdownButtonFormField<String>(
            value: _station,
            isExpanded: true,
            decoration: _field('Station'),
            style: const TextStyle(fontSize: 20, color: _ink),
            items: [
              for (final s in stationNative.keys)
                DropdownMenuItem(value: s, child: Text(s)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => _station = v);
            },
          ),
          const SizedBox(height: 14),
          _bigButton(_listening ? 'Listening...' : 'Say the station',
              _listening ? Icons.mic : Icons.mic_none, () {
            _listenOnce((words) {
              final f = _stationsIn(words.toLowerCase());
              if (f.isEmpty) {
                _speak(strings[_lang]!['voiceNo']!);
              } else {
                setState(() => _station = f.first);
                _speak(_mt('here').replaceAll('{s}', _sn(f.first)));
              }
            });
          }, tonal: true),
          const SizedBox(height: 12),
          _bigButton('Continue', Icons.arrow_forward, _submitStation),
        ],
            subtitle:
                'You can change it any time by saying: "I am at Kandivali".');
        break;
      case 'consent':
        screen = _onboardFrame('Before we start', 7, [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              color: const Color(0xFFF3F5F9),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Text(
              'RailSetu uses the camera to describe your surroundings. '
              'Photos are not saved.\n\n'
              'Your position, gestures and alerts are shown to station staff '
              'under an anonymous ID. Your name and number are not shared.\n\n'
              'RailSetu assists you. Please keep using your cane or guide.',
              style: TextStyle(fontSize: 17, height: 1.45, color: _ink),
            ),
          ),
          const SizedBox(height: 18),
          TextField(
            controller: _pinCtrl,
            keyboardType: TextInputType.number,
            obscureText: true,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(4),
            ],
            style: const TextStyle(fontSize: 22, letterSpacing: 8, color: _ink),
            decoration: _field('Helper PIN (4 digits)'),
          ),
          const SizedBox(height: 6),
          const Text(
              'Only the helper or family member knows this PIN. It protects settings and sign out.',
              style: TextStyle(fontSize: 13, color: _muted)),
          const SizedBox(height: 14),
          _bigButton('I agree', Icons.verified_user, _agreeConsent),
        ]);
        break;
      default:
        screen = Center(
          child: Semantics(
            label: 'Loading RailSetu',
            child: const CircularProgressIndicator(),
          ),
        );
    }
    return Theme(
      data: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorSchemeSeed: _brand,
        scaffoldBackgroundColor: Colors.white,
      ),
      child: Container(color: Colors.white, child: screen),
    );
  }

  @override
  void dispose() {
    _walking = false;
    _beat?.cancel();
    _healthTimer?.cancel();
    _shakeSub?.cancel();
    _simRun++;
    _simRunning = false;
    _pulseCtrl.dispose();
    _phoneCtrl.dispose();
    _pinCtrl.dispose();
    _otpCtrl.dispose();
    _nameCtrl.dispose();
    _ecNameCtrl.dispose();
    _ecPhoneCtrl.dispose();
    _player.dispose();
    _sfx.dispose();
    _sosTimer?.cancel();
    _tts.stop();
    _trainCtrl.dispose();
    super.dispose();
  }

  // ---------------- speech, haptics, log ----------------
  // ---------------- speech (natural server voice + device fallback) ----------------
  // ---------------- sound cues, help, contrast ----------------
  Future<void> _earcon(String kind) async {
    if (!_sounds) return;
    try {
      final notes = earconNotes[kind];
      if (notes == null) return;
      final bytes = _tones.putIfAbsent(kind, () => makeWav(notes));
      await _sfx.stop();
      await _sfx.play(BytesSource(bytes));
    } catch (_) {}
  }

  void _speakHelp() {
    _sendEvent('gestures', 'help', 'instructions requested');
    _speak(strings[_lang]!['helpText']!);
  }

  void _toggleContrast() {
    setState(() => _highContrast = !_highContrast);
    _speak(_highContrast ? 'High contrast on.' : 'High contrast off.');
  }

  void _finishPending() {
    final c = _pending;
    if (c != null && !c.isCompleted) c.complete();
  }

  // Speaks and finishes when the speech has finished (or was interrupted).
  Future<void> _speak(String text, {bool urgent = false}) async {
    _lastSpoken = text;
    if (mounted) setState(() => _caption = text);
    _finishPending(); // release anyone waiting on older speech
    final done = Completer<void>();
    _pending = done;
    await _tts.stop();
    try {
      await _player.stop();
    } catch (_) {}
    var played = false;
    // Urgent warnings use the instant device voice, never the network.
    if (_neural && !urgent) played = await _speakNeural(text, done);
    if (!played && !done.isCompleted && identical(_pending, done)) {
      await _speakDevice(text, done);
    }
  }

  Future<bool> _speakNeural(String text, Completer<void> done) async {
    try {
      final url =
          '$describeUrl/speak?lang=$_lang&text=${Uri.encodeQueryComponent(text)}';
      final res =
          await http.get(Uri.parse(url)).timeout(const Duration(seconds: 8));
      if (res.statusCode != 200 || res.bodyBytes.isEmpty) return false;
      if (done.isCompleted) return true; // a newer message took over
      StreamSubscription<void>? sub;
      sub = _player.onPlayerComplete.listen((_) {
        if (!done.isCompleted) done.complete();
        sub?.cancel();
      });
      await _player.play(UrlSource(url));
      await done.future.timeout(const Duration(seconds: 30), onTimeout: () {});
      sub?.cancel();
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> _speakDevice(String text, Completer<void> done) async {
    try {
      await _tts.setLanguage(ttsCodes[_lang]!);
      await _applyVoice();
      await _tts.setSpeechRate(_rate);
      await _tts.setPitch(_pitch);
      _tts.setCompletionHandler(() {
        if (!done.isCompleted) done.complete();
      });
      _tts.setCancelHandler(() {
        if (!done.isCompleted) done.complete();
      });
      if (done.isCompleted) return;
      await _tts.speak(text);
      await done.future.timeout(const Duration(seconds: 25), onTimeout: () {});
    } catch (_) {}
  }

  Future<void> _loadVoices() async {
    try {
      final raw = await _tts.getVoices;
      if (raw is! List) return;
      final list = <Map<String, String>>[];
      for (final v in raw) {
        if (v is Map) {
          final name = (v['name'] ?? '').toString();
          final loc = (v['locale'] ?? '').toString().replaceAll('_', '-');
          if (name.isNotEmpty) list.add({'name': name, 'locale': loc});
        }
      }
      if (!mounted) return;
      setState(() {
        _voices = list;
        for (final code in langOrder) {
          final best = _bestVoice(code);
          if (best.isNotEmpty) _voiceName.putIfAbsent(code, () => best);
        }
      });
    } catch (_) {}
  }

  List<Map<String, String>> _voicesFor(String lang) {
    final list = _voices
        .where((v) => (v['locale'] ?? '').toLowerCase().startsWith(lang))
        .toList();
    list.sort((a, b) => _voiceScore(b, lang).compareTo(_voiceScore(a, lang)));
    return list;
  }

  int _voiceScore(Map<String, String> v, String lang) {
    final n = (v['name'] ?? '').toLowerCase();
    final l = (v['locale'] ?? '').toLowerCase();
    var s = 0;
    if (lang == 'en') {
      if (l.startsWith('en-in')) {
        s += 6;
      } else if (l.startsWith('en-gb') || l.startsWith('en-us')) {
        s += 3;
      }
    } else if (l.startsWith(lang)) {
      s += 6;
    }
    for (final k in ['neural', 'natural', 'premium', 'enhanced', 'siri']) {
      if (n.contains(k)) s += 5;
    }
    if (n.contains('google')) s += 4;
    if (n.contains('network')) s += 3;
    for (final k in [
      'rishi', 'lekha', 'neerja', 'heera', 'swara', 'aarohi', 'veena',
      'kalpana', 'hemant', 'samantha'
    ]) {
      if (n.contains(k)) s += 2;
    }
    if (n.contains('compact') || n.contains('espeak')) s -= 4;
    return s;
  }

  String _bestVoice(String lang) {
    final list = _voicesFor(lang);
    return list.isEmpty ? '' : (list.first['name'] ?? '');
  }

  Future<void> _applyVoice() async {
    final name = _voiceName[_lang];
    if (name == null || name.isEmpty) return;
    for (final v in _voices) {
      if (v['name'] == name) {
        try {
          await _tts.setVoice({'name': name, 'locale': v['locale'] ?? ''});
        } catch (_) {}
        return;
      }
    }
  }

  // ---------- Battery and connection warnings ----------
  void _startHealthWatch() {
    _healthTimer?.cancel();
    _healthTimer =
        Timer.periodic(const Duration(seconds: 15), (_) => _healthCheck());
  }

  Future<void> _healthCheck() async {
    if (!mounted || _stage != 'home') return;
    _healthTick++;
    await _checkConnection();
    if (_healthTick % 4 == 0) await _checkBattery();
  }

  // The voice and vision server is reached over the internet or Wi-Fi, so
  // if it stops answering the user is told, and told again when it is back.
  Future<void> _checkConnection() async {
    var ok = false;
    try {
      await http
          .get(Uri.parse('$describeUrl/'))
          .timeout(const Duration(seconds: 4));
      ok = true;
    } catch (_) {}
    if (!mounted) return;
    if (ok) {
      _netFails = 0;
      if (_netDown) {
        _netDown = false;
        _sendEvent('navigation', 'connection_restored', 'Server reachable again');
        _earcon('ok');
        _speak(_mt('netUp'));
      }
    } else {
      _netFails++;
      if (_netFails >= 2 && !_netDown) {
        _netDown = true;
        _sendEvent('navigation', 'connection_lost', 'Server not reachable');
        _vibrate(1);
        _speak(_mt('netDown'));
      }
    }
  }

  Future<void> _checkBattery() async {
    try {
      final level = await _battery.batteryLevel;
      final state = await _battery.batteryState;
      final charging =
          state == BatteryState.charging || state == BatteryState.full;
      if (charging || level > 20) {
        _batLowSaid = false;
        _batCritSaid = false;
        return;
      }
      if (level <= 10 && !_batCritSaid) {
        _batCritSaid = true;
        _batLowSaid = true;
        _sendEvent('navigation', 'battery_critical', 'Battery $level percent');
        _vibrate(1);
        _speak(_mt('batCrit').replaceAll('{n}', '$level'));
      } else if (level <= 20 && !_batLowSaid) {
        _batLowSaid = true;
        _sendEvent('navigation', 'battery_low', 'Battery $level percent');
        _speak(_mt('batLow').replaceAll('{n}', '$level'));
      }
    } catch (_) {
      // Some browsers do not allow battery reading; the app just skips it.
    }
  }

  // Stations the train passes between the start and the destination.
  List<String> _stopsBetween() {
    final a = westernLine.indexOf(_station);
    final b = westernLine.indexOf(_dest);
    if (a < 0 || b < 0 || a == b) return const [];
    final out = a < b
        ? westernLine.sublist(a + 1, b)
        : westernLine.sublist(b + 1, a).reversed.toList();
    return out.length > 4 ? out.sublist(out.length - 4) : out;
  }

  Future<void> _testConnections() async {
    setState(() => _connStatus = 'Testing...');
    var dash = 'not reachable';
    var photo = 'not reachable';
    try {
      final r = await http
          .get(Uri.parse('$dashboardUrl/api/health'))
          .timeout(const Duration(seconds: 4));
      if (r.statusCode == 200) dash = 'connected';
    } catch (_) {}
    try {
      final r = await http
          .get(Uri.parse('$describeUrl/'))
          .timeout(const Duration(seconds: 4));
      if (r.statusCode == 200) {
        final d = jsonDecode(r.body) as Map<String, dynamic>;
        photo = 'running (${d['mode'] ?? 'ok'}, voice: ${d['voice'] ?? 'n/a'})';
      }
    } catch (_) {}
    if (mounted) {
      setState(() => _connStatus = 'Dashboard backend: $dash\nPhoto + voice server: $photo');
    }
  }


  Future<void> _vibrate(int level) async {
    final has = await Vibration.hasVibrator();
    if (has != true) return;
    if (level == 0) {
      Vibration.vibrate(duration: 80);
    } else if (level == 1) {
      Vibration.vibrate(pattern: [0, 200, 150, 200]);
    } else {
      Vibration.vibrate(pattern: [0, 500, 100, 500, 100, 500]);
    }
  }

  String _two(int n) => n < 10 ? '0$n' : '$n';

  void _log(String message) {
    final t = DateTime.now();
    final stamp = '${_two(t.hour)}:${_two(t.minute)}:${_two(t.second)}';
    if (!mounted) return;
    setState(() {
      _logs.insert(0, '$stamp   $message');
      if (_logs.length > 6) _logs.removeLast();
    });
  }

  // ---------------- admin dashboard reporting ----------------
  // Never blocks the app: short timeout, errors ignored.
  Future<void> _post(String path, Map<String, dynamic> body) async {
    try {
      await http
          .post(Uri.parse('$dashboardUrl$path'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode(body))
          .timeout(const Duration(seconds: 4));
    } catch (_) {}
  }

  double _now() => DateTime.now().millisecondsSinceEpoch / 1000;

  void _sendEvent(String feature, String kind, [String detail = '']) {
    _post('/api/event', {
      'user_id': _userId,
      'feature': feature,
      'kind': kind,
      'detail': detail.length > 140 ? detail.substring(0, 139) : detail,
      'timestamp': _now(),
    });
  }

  void _sendAlert(String type, String message) {
    final m = _edgeMetres(_uy);
    _post('/api/alert', {
      'user_id': _userId,
      'alert_type': type,
      'zone_label': _zoneLabel(),
      'distance_to_edge_m': _distM(),
      'message': message,
      'timestamp': _now(),
    });
  }

  // Our map (track on top) -> her dashboard map (420 x 300, edge at y=280).
  double _dashX() => _jActive ? _jx * 3.5 : _ux * 420;
  double _dashY() {
    if (_jActive) return 300 - _jy * 4.0;
    final m = _edgeMetres(_uy).clamp(0.0, platformDepthM).toDouble();
    return 280 - m * 20;
  }

  // metres from the platform edge, for whichever position is live
  double _distM() {
    if (_jActive) return math.max(0.0, _jy - stationEdgeY);
    final m = _edgeMetres(_uy);
    return m < 0 ? 0.0 : m;
  }

  String _zoneLabel() {
    if (_jActive) return _jNearLabel.isEmpty ? 'Station' : _jNearLabel;
    String best = 'Platform';
    double bestD = double.infinity;
    for (final b in dashBeacons) {
      final dx = _dashX() - (b['x'] as double);
      final dy = _dashY() - (b['y'] as double);
      final d = dx * dx + dy * dy;
      if (d < bestD) {
        bestD = d;
        best = b['label'] as String;
      }
    }
    return best;
  }

  void _sendPosition() {
    final m = _edgeMetres(_uy);
    _post('/api/position', {
      'user_id': _userId,
      'zone_label': _zoneLabel(),
      'x': _dashX(),
      'y': _dashY(),
      'distance_to_edge_m': _distM(),
      'status': ['safe', 'warning', 'danger'][_level],
      'is_lost': false,
      'language': _lang,
      'online': true,
      'safety_mode': 'none',
      'destination': _jActive
          ? (_jTarget.isEmpty ? null : _jTarget)
          : (_selected == null ? null : strings['en']!['am_$_selected']),
      'target_train_number': _trainCtrl.text.trim().isEmpty
          ? trainNumber
          : _trainCtrl.text.trim(),
      'updated_at': _now(),
    });
  }

  void _sos() {
    _sosTimer?.cancel();
    _sosTimer = null;
    final msg = strings[_lang]!['sosSent']!;
    _vibrate(2);
    _earcon('sos');
    _log(msg);
    _speak(msg, urgent: true);
    _sendEvent('gestures', 'two_finger_long_press', 'SOS');
    _sendEvent('sos', 'sos_triggered', 'User triggered the SOS gesture');
    _sendAlert('sos',
        'SOS at $_station station. Railway Police and station in-charge to respond.');
    _showSosHelp();
  }

  static const Map<String, String> _sosHelpText = {
    'en': 'Help is being alerted. The station in charge can see your alert on the dashboard. To call for help: Railway Police, one eight two. Railway helpline, one three nine. National emergency, one one two. Ambulance, one zero eight.',
    'hi': 'मदद के लिए अलर्ट भेजा गया है। स्टेशन प्रभारी आपका अलर्ट देख सकते हैं। मदद के लिए कॉल करें: रेलवे पुलिस, एक आठ दो। रेलवे हेल्पलाइन, एक तीन नौ। राष्ट्रीय आपातकाल, एक एक दो। एम्बुलेंस, एक शून्य आठ।',
    'mr': 'मदतीसाठी अलर्ट पाठवला आहे. स्टेशन प्रभारी तुमचा अलर्ट पाहू शकतात. मदतीसाठी कॉल करा: रेल्वे पोलीस, एक आठ दोन. रेल्वे हेल्पलाइन, एक तीन नऊ. राष्ट्रीय आपत्कालीन, एक एक दोन. रुग्णवाहिका, एक शून्य आठ.',
  };

  void _showSosHelp() {
    if (!mounted) return;
    final ec = _ecPhone.isEmpty ? '' : '\n$_ecName: $_ecPhone';
    Future.delayed(const Duration(milliseconds: 2500), () {
      _speak(_sosHelpText[_lang] ?? _sosHelpText['en']!, urgent: true);
    });
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('SOS sent'),
        content: Text(
            'Station in-charge alerted on the dashboard ($_station).\n\n'
            'Railway Police: 182\n'
            'Railway helpline: 139\n'
            'National emergency: 112\n'
            'Ambulance: 108$ec'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close')),
        ],
      ),
    );
  }

  // ---------------- position -> danger level ----------------
  double _edgeMetres(double y) => (y - edgeY) / (1 - edgeY) * platformDepthM;

  void _moveUser(double x, double y) {
    _jActive = false;
    final nx = x.clamp(0.04, 0.96).toDouble();
    final ny = y.clamp(0.04, 0.97).toDouble();
    final m = _edgeMetres(ny);
    final lv = m < dangerM ? 2 : (m < cautionM ? 1 : 0);
    final changed = lv != _level;
    setState(() {
      _ux = nx;
      _uy = ny;
      _level = lv;
    });
    if (changed) {
      final msg = strings[_lang]![levelKeys[lv]]!;
      _vibrate(lv);
      _earcon(levelKeys[lv]);
      _log(msg);
      _speak(msg, urgent: lv == 2);
      _sendPosition();
      if (lv == 2 &&
          DateTime.now().difference(_lastEdgeAlert).inSeconds >= 10) {
        _lastEdgeAlert = DateTime.now();
        _sendAlert('edge_proximity',
            'User is ${_edgeMetres(_uy).toStringAsFixed(1)}m from the platform edge.');
        _sendEvent('edge_safety', 'on_device',
            'Edge warning (simulated position)');
      }
    }
  }

  void _dragTo(Offset p, double w, double h) {
    if (_walking) return;
    _moveUser(p.dx / w, p.dy / h);
  }

  // ---------------- amenity guidance ----------------
  void _announceAmenity(String id) {
    final a = amenityPoints[id]!;
    final dx = (a.dx - _ux) * mapWidthM;
    final dy = (a.dy - _uy) * mapDepthM;
    final dist = math.sqrt(dx * dx + dy * dy);
    // 0 degrees = straight ahead (towards the track), positive = right
    final deg = math.atan2(dx, -dy) * 180 / math.pi;
    final sector = ((((deg + 22.5) % 360) + 360) % 360 / 45).floor() % 8;
    final dir = strings[_lang]!['dir$sector']!;
    final name = strings[_lang]!['am_$id']!;
    final msg = strings[_lang]!['amenityMsg']!
        .replaceAll('{name}', name)
        .replaceAll('{m}', dist.round().toString())
        .replaceAll('{dir}', dir);
    setState(() => _selected = id);
    _vibrate(0);
    _log(msg);
    _speak(msg);
    _sendEvent('amenity_finder', 'amenity_requested', msg);
  }

  void _findAmenity() {
    final id = amenityIds[_amenityStep % amenityIds.length];
    _amenityStep++;
    _announceAmenity(id);
  }

  // ---------------- train status ----------------
  Future<void> _trainStatus() async {
    final typed = _trainCtrl.text.trim();
    final number = typed.isEmpty ? trainNumber : typed;
    _speak(strings[_lang]!['checking']!);

    String name = number;
    int? delay;
    String fallback = '';
    bool failed = false;

    if (_demoData) {
      name = 'MUMBAI RAJDHANI';
      delay = _demoDelayed ? 12 : 0;
    } else {
      try {
        final res = await http
            .get(Uri.parse('$backendUrl/train-status/$number'))
            .timeout(const Duration(seconds: 8));
        if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
        final d = jsonDecode(res.body) as Map<String, dynamic>;
        final raw = d['delay_minutes'] ?? d['delayMinutes'];
        name = (d['train_name'] ?? d['trainName'] ?? number).toString();
        if (raw is num) {
          delay = raw.toInt();
        } else {
          fallback = (d['spoken_message_en'] ?? '').toString();
        }
      } catch (e) {
        failed = true;
      }
    }

    final dl = delay;
    String msg;
    if (failed) {
      msg = strings[_lang]!['trainError']!;
    } else if (dl != null) {
      msg = dl <= 0
          ? strings[_lang]!['onTime']!.replaceAll('{name}', name)
          : strings[_lang]!['late']!
              .replaceAll('{name}', name)
              .replaceAll('{n}', '$dl');
    } else if (fallback.isNotEmpty) {
      msg = fallback;
    } else {
      msg = strings[_lang]!['trainError']!;
    }

    if (!mounted) return;
    setState(() {
      _trainName = name;
      _trainDelay = failed ? null : dl;
      _trainFailed = failed;
    });
    _log(msg);
    _speak(msg);
    _sendEvent('train_info', 'train_announced', '$number $msg');
  }

  // ---------------- language ----------------
  void _setLang(String code) {
    final old = _lang;
    setState(() => _lang = code);
    if (_onboarded) _savePrefs();
    _speak(strings[_lang]!['langSet']!);
    _sendEvent('language', 'language_changed', '$old -> $code');
  }

  void _changeLang(int direction) {
    final i = langOrder.indexOf(_lang);
    _setLang(langOrder[(i + direction + 3) % 3]);
  }

  // ---------------- auto walkthrough ----------------
  Future<void> _animateTo(double tx, double ty) async {
    final sx = _ux;
    final sy = _uy;
    for (var i = 1; i <= 20; i++) {
      if (!mounted || !_walking) return;
      await Future.delayed(const Duration(milliseconds: 40));
      _moveUser(sx + (tx - sx) * i / 20, sy + (ty - sy) * i / 20);
    }
  }

  Future<void> _playWalkthrough() async {
    if (_walking) return;
    setState(() {
      _walking = true;
      _selected = null;
    });
    const points = [
      Offset(0.50, 0.92),
      Offset(0.50, 0.55),
      Offset(0.50, 0.38),
      Offset(0.50, 0.29),
      Offset(0.50, 0.60),
      Offset(0.20, 0.55),
      Offset(0.85, 0.90),
    ];
    for (var i = 0; i < points.length; i++) {
      if (!mounted || !_walking) return;
      await _animateTo(points[i].dx, points[i].dy);
      if (!mounted || !_walking) return;
      if (i == 5) _announceAmenity('water');
      if (i == points.length - 1) _announceAmenity('exit');
      await Future.delayed(const Duration(milliseconds: 1600));
    }
    if (mounted) setState(() => _walking = false);
  }

  void _resetDemo() {
    _walking = false;
    _tts.stop();
    setState(() {
      _ux = 0.5;
      _uy = 0.92;
      _level = 0;
      _selected = null;
      _caption = 'Drag the dot toward the platform edge.';
    });
  }

  // ---------------- live train board (from the dashboard backend) ----------------
  // Western Line train board (demo timetable built from the clock).
  Future<void> _nextTrains({String? dest, String? kind}) async {
    final fi = westernLine.indexOf(_station);
    if (fi < 0) {
      await _nextTrainsBackend();
      return;
    }
    final di = dest == null ? -1 : westernLine.indexOf(dest);
    if (dest != null && di == fi) {
      _speak(_mt('wlSame').replaceAll('{s}', _sn(_station)));
      return;
    }
    final now = DateTime.now();
    final minOfDay = now.hour * 60 + now.minute;
    final fastHere = westernFastStops.contains(_station);

    // Minutes until the next train of a type in one direction (up = Churchgate).
    int? nextOf(bool up, bool fast) {
      if (fast && !fastHere) return null;
      for (var m = 0; m < 30; m++) {
        final t = minOfDay + m + (up ? 0 : 2);
        final mod = fast ? 10 : 5;
        final add = fast ? 2 : 0;
        if ((((t - fi + add) % mod) + mod) % mod == 0) return m;
      }
      return null;
    }

    String platformOf(bool up, bool fast) =>
        up ? (fast ? '2' : '1') : (fast ? '4' : '3');

    String dirLine(bool up, {bool wantSlow = true, bool wantFast = true}) {
      final term = up ? 'Churchgate' : 'Virar';
      final b = StringBuffer(_mt('wlHead').replaceAll('{d}', _sn(term)));
      if (wantSlow) {
        final m = nextOf(up, false);
        if (m != null) {
          b.write(' ');
          b.write((m == 0 ? _mt('wlNowSlow') : _mt('wlSlow'))
              .replaceAll('{m}', '$m')
              .replaceAll('{p}', platformOf(up, false)));
        }
      }
      if (wantFast) {
        final m = nextOf(up, true);
        if (m != null) {
          b.write(' ');
          b.write((m == 0 ? _mt('wlNowFast') : _mt('wlFast'))
              .replaceAll('{m}', '$m')
              .replaceAll('{p}', platformOf(up, true)));
        }
      }
      return b.toString();
    }

    final parts = <String>[
      _mt('wlDemo'),
      _mt('trainsAt').replaceAll('{s}', _sn(_station)),
    ];
    if (di >= 0) {
      final up = di < fi;
      final slowStops = (di - fi).abs();
      final lo = math.min(di, fi), hi = math.max(di, fi);
      var fastStops = 0;
      for (var i = lo + 1; i <= hi; i++) {
        if (westernFastStops.contains(westernLine[i])) fastStops++;
      }
      final fastOk = fastHere && westernFastStops.contains(dest!);
      parts.add(fastOk
          ? _mt('wlStops')
              .replaceAll('{d}', _sn(dest))
              .replaceAll('{n}', '$slowStops')
              .replaceAll('{f}', '$fastStops')
          : _mt('wlStopsSlow')
              .replaceAll('{d}', _sn(dest!))
              .replaceAll('{n}', '$slowStops'));
      parts.add(dirLine(up,
          wantSlow: kind != 'fast' || !fastOk,
          wantFast: kind != 'slow' && fastOk));
    } else {
      final upOnly = fi == 0;
      final downOnly = fi == westernLine.length - 1;
      if (!upOnly) {
        parts.add(dirLine(true,
            wantSlow: kind != 'fast', wantFast: kind != 'slow'));
      }
      if (!downOnly) {
        parts.add(dirLine(false,
            wantSlow: kind != 'fast', wantFast: kind != 'slow'));
      }
    }
    final msg = parts.join(' ');
    if (!mounted) return;
    _earcon('ok');
    _log(msg);
    _speak(msg);
    _sendEvent('train_info', 'train_announced', msg);
  }

  Future<void> _nextTrainsBackend() async {
    _speak(strings[_lang]!['checking']!);
    List<Map<String, dynamic>> trains = [];
    bool failed = false;
    final nowS = _now();
    if (_demoData) {
      trains = [
        {'train_name': 'Mumbai Rajdhani Express', 'platform': '3', 'scheduled_arrival': nowS + 240},
        {'train_name': 'Punjab Mail', 'platform': '6', 'scheduled_arrival': nowS + 780},
      ];
    } else {
      try {
        final res = await http
            .get(Uri.parse('$dashboardUrl/api/trains/${stationCode[_station] ?? 'BVI'}'))
            .timeout(const Duration(seconds: 6));
        if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
        trains = (jsonDecode(res.body) as List).cast<Map<String, dynamic>>();
      } catch (_) {
        failed = true;
      }
    }
    String msg;
    if (failed) {
      msg = strings[_lang]!['trainErr']!;
    } else if (trains.isEmpty) {
      msg = strings[_lang]!['trainNone']!;
    } else {
      final parts = <String>[];
      for (final t in trains.take(2)) {
        final m =
            (((t['scheduled_arrival'] as num).toDouble() - nowS) / 60).round();
        final when = m <= 0
            ? strings[_lang]!['trainNow']!
            : strings[_lang]!['trainIn']!.replaceAll('{m}', '$m');
        parts.add(strings[_lang]!['trainNext']!
            .replaceAll('{name}', (t['train_name'] ?? '').toString())
            .replaceAll('{p}', (t['platform'] ?? '').toString())
            .replaceAll('{when}', when));
      }
      msg = '${_mt('trainsAt').replaceAll('{s}', _sn(_station))} ${parts.join(' ')}';
    }
    if (!mounted) return;
    _earcon(failed ? 'error' : 'ok');
    _log(msg);
    _speak(msg);
    if (!failed) _sendEvent('train_info', 'train_announced', msg);
  }

  // ---------------- read a sign aloud (photo -> OCR on your Mac) ----------------
  Future<void> _readSign() async {
    if (_demoData) {
      final m = strings[_lang]!['signIntro']!
          .replaceAll('{text}', 'Platform 3. Mumbai Rajdhani Express. Exit.');
      _log(m);
      _speak(m);
      _sendEvent('sign_reading', 'sign_read', m);
      return;
    }
    _speak(_mt('photo'));
    String msg;
    try {
      final bytes = await _autoPhoto();
      if (bytes == null) {
        _speak(strings[_lang]!['noPhoto']!);
        return;
      }
      final req =
          http.MultipartRequest('POST', Uri.parse('$describeUrl/read-sign'));
      req.files.add(
          http.MultipartFile.fromBytes('file', bytes, filename: 'sign.jpg'));
      final streamed = await req.send().timeout(const Duration(seconds: 90));
      final res = await http.Response.fromStream(streamed);
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final d = jsonDecode(res.body) as Map<String, dynamic>;
      final text = (d['text'] ?? '').toString().trim();
      msg = text.isEmpty
          ? strings[_lang]!['signNone']!
          : strings[_lang]!['signIntro']!.replaceAll('{text}', text);
      if (text.isNotEmpty) _sendEvent('sign_reading', 'sign_read', text);
    } catch (e) {
      msg = strings[_lang]!['signErr']!;
    }
    if (!mounted) return;
    _earcon(msg == strings[_lang]!['signErr']! ? 'error' : 'ok');
    _log(msg);
    _speak(msg);
  }

  // ---------------- voice commands ----------------
  bool _has(String w, List<String> keys) => keys.any((k) => w.contains(k));

  // ---------------- microphone (shared by every voice feature) ----------------
  bool _speechReady = false;
  bool _speechHandled = false;
  String _lastWords = '';
  Timer? _listenWatch;
  void Function(String)? _speechCb;

  Future<bool> _initSpeech() async {
    if (_speechReady) return true;
    try {
      _speechReady = await _speech
          .initialize(
            onError: (e) => _endListen(error: e.errorMsg),
            onStatus: (st) {
              if (st == 'done' || st == 'notListening') _endListen();
            },
          )
          .timeout(const Duration(seconds: 10), onTimeout: () => false);
    } catch (_) {
      _speechReady = false;
    }
    return _speechReady;
  }

  // Called when the microphone stops without a final answer.
  void _endListen({String? error}) {
    _listenWatch?.cancel();
    if (!_listening) return;
    if (mounted) setState(() => _listening = false);
    final cb = _speechCb;
    _speechCb = null;
    if (cb == null || _speechHandled) return;
    _speechHandled = true;
    final w = _lastWords.trim();
    if (w.isEmpty) {
      if (mounted) {
        setState(() => _caption =
            error == null ? 'I did not hear anything.' : 'Voice error: $error');
      }
      _earcon('error');
      _speak(strings[_lang]!['voiceNo']!);
    } else {
      cb(w);
    }
  }

  Future<void> _listenWith(void Function(String words) onWords) async {
    if (_listening) {
      // Pressing the button again stops listening.
      try {
        await _speech.stop();
      } catch (_) {}
      _endListen();
      return;
    }
    if (mounted) setState(() => _caption = 'Getting the microphone...');
    try {
      await _tts.stop().timeout(const Duration(seconds: 1));
    } catch (_) {}
    final ok = await _initSpeech();
    if (!ok) {
      if (mounted) {
        setState(() => _caption =
            'Voice is not available. Allow the microphone: click the lock icon in the address bar, set Microphone to Allow, then reload.');
      }
      _earcon('error');
      _speak(strings[_lang]!['voiceUnavail']!);
      return;
    }
    _vibrate(0);
    _earcon('listen');
    _speechHandled = false;
    _lastWords = '';
    _speechCb = onWords;
    if (mounted) {
      setState(() {
        _listening = true;
        _caption = 'Listening...';
      });
    }
    _listenWatch?.cancel();
    _listenWatch = Timer(const Duration(seconds: 14), () async {
      try {
        await _speech.stop();
      } catch (_) {}
      _endListen();
    });
    const loc = {'en': 'en_IN', 'hi': 'hi_IN', 'mr': 'mr_IN'};
    try {
      await _speech.listen(
        localeId: loc[_lang],
        listenFor: const Duration(seconds: 8),
        pauseFor: const Duration(seconds: 3),
        onResult: (r) {
          _lastWords = r.recognizedWords;
          if (r.finalResult && !_speechHandled) {
            _speechHandled = true;
            _listenWatch?.cancel();
            _speechCb = null;
            if (mounted) setState(() => _listening = false);
            onWords(r.recognizedWords);
          }
        },
      );
    } catch (e) {
      _endListen(error: e.toString());
    }
  }

  Future<void> _listenCommand() => _listenWith(_handleVoice);

  void _whereAmI() {
    final msg = _jNearLabel.isNotEmpty
        ? _mt('whereNear')
            .replaceAll('{s}', _sn(_station))
            .replaceAll('{b}', _jNearLabel)
        : _mt('whereNone').replaceAll('{s}', _sn(_station));
    _log(msg);
    _speak(msg);
    _sendEvent('positioning', 'where_am_i', msg);
  }

  void _coachInfo() {
    final msg = _mt('coach');
    _log(msg);
    _speak(msg);
  }

  void _handleVoice(String words) {
    final w = words.toLowerCase().trim();
    if (w.isEmpty) {
      _speak(strings[_lang]!['voiceNo']!);
      return;
    }
    _log('Voice: $w');
    _sendEvent('gestures', 'voice_command', w);
    final stationsHeard = _stationsIn(w);
    if (_has(w, ['stop journey', 'cancel journey', 'stop guiding', 'रुको', 'यात्रा रोक', 'थांबा'])) {
      _stopJourney();
      _speak(_mt('stopped'));
    } else if (_has(w, ['where am i', 'where am', 'मैं कहाँ', 'मैं कहां', 'मी कुठे'])) {
      _whereAmI();
    } else if (_has(w, ['coach', 'compartment', 'डिब्बा', 'डब्बा', 'डबा'])) {
      _coachInfo();
    } else if (_has(w, ['news', 'headline', 'delay', 'late running', 'gujarat', 'vapi', 'surat', 'vadodara', 'ahmedabad', 'समाचार', 'खबर', 'बातम्या', 'बातमी'])) {
      _readNews(w);
    } else if (_has(w, ['next train', 'next local', 'when is', 'when does', 'timing', 'schedule', 'timetable', 'time table', 'fast train', 'slow train', 'fast local', 'slow local', 'अगली ट्रेन', 'अगली लोकल', 'वेळापत्रक', 'पुढची गाडी', 'पुढची लोकल', 'फास्ट', 'स्लो', 'धीमी'])) {
      final k = _has(w, ['fast', 'फास्ट'])
          ? 'fast'
          : (_has(w, ['slow', 'स्लो', 'धीमी']) ? 'slow' : null);
      _nextTrains(
          dest: stationsHeard.isNotEmpty ? stationsHeard.last : null, kind: k);
    } else if (stationsHeard.isNotEmpty || _has(w, ['journey'])) {
      _planTrip(w, stationsHeard);
    } else if (_has(w, ['instructions', 'commands', 'what can you do', 'how to use', 'निर्देश', 'सूचना', 'कमांड', 'आदेश'])) {
      _speakHelp();
    } else if (_has(w, ['sos', 'help', 'emergency', 'मदद', 'मदत', 'बचाओ'])) {
      _sos();
    } else if (_has(w, ['water', 'पानी', 'पाणी'])) {
      _announceAmenity('water');
    } else if (_has(w, ['bench', 'बेंच', 'बाक'])) {
      _announceAmenity('bench');
    } else if (_has(w, ['food', 'eat', 'खाना', 'खाने', 'जेवण', 'खाद्य'])) {
      _announceAmenity('food');
    } else if (_has(w, ['exit', 'बाहर', 'निकास', 'बाहेर'])) {
      _announceAmenity('exit');
    } else if (_has(w, ['train', 'ट्रेन', 'गाड़ी', 'गाडी'])) {
      _nextTrains();
    } else if (_has(w, ['around', 'surround', 'आसपास', 'आजूबाजू', 'आजुबाजू'])) {
      _describeSurroundings();
    } else if (_has(w, ['danger', 'edge', 'खतरा', 'धोका', 'किनारा'])) {
      _checkDanger();
    } else if (_has(w, ['repeat', 'again', 'दोबारा', 'पुन्हा', 'फिर से'])) {
      _repeatLast();
    } else if (_has(w, ['hindi', 'हिंदी', 'हिन्दी'])) {
      _setLang('hi');
    } else if (_has(w, ['marathi', 'मराठी'])) {
      _setLang('mr');
    } else if (_has(w, ['english', 'अंग्रेज', 'इंग्रजी'])) {
      _setLang('en');
    } else {
      _speak(_mt('heard').replaceAll('{w}', words));
    }
  }

  // ---------------- shake the phone 3 times = SOS ----------------
  void _startShake() {
    try {
      _shakeSub = accelerometerEventStream().listen((e) {
        if (!_shakeSos) return;
        final g = math.sqrt(e.x * e.x + e.y * e.y + e.z * e.z);
        if (g < 28) return;
        final now = DateTime.now();
        _shakes.removeWhere((t) => now.difference(t).inMilliseconds > 1500);
        if (_shakes.isNotEmpty &&
            now.difference(_shakes.last).inMilliseconds < 150) {
          return;
        }
        _shakes.add(now);
        if (_shakes.length >= 3 &&
            now.difference(_lastShakeSos).inSeconds >= 10) {
          _lastShakeSos = now;
          _shakes.clear();
          _sendEvent('gestures', 'shake', 'shake to SOS');
          _sos();
        }
      }, onError: (_) {});
    } catch (_) {}
  }

  // ---------------- gesture mode actions ----------------
  void _whatsAround() {
    _sendEvent('gestures', 'single_tap', 'what is around me');
    _describeSurroundings();
  }

  void _trainLongPress() {
    _sendEvent('gestures', 'long_press', 'next trains');
    _nextTrains();
  }

  // Builds the spoken sentence from detected objects, in the chosen language.
  // Each object looks like {label: 'person', left: 0, center: 2, right: 1}.
  String _sceneMessage(List<Map<String, dynamic>> objects) {
    final labels = sceneLabels[_lang]!;
    final parts = <String>[];
    for (final o in objects) {
      final raw = (o['label'] ?? '').toString();
      final names = labels[raw];
      void add(int n, String where) {
        if (n <= 0) return;
        final word = names == null ? raw : (n == 1 ? names[0] : names[1]);
        parts.add('$n $word $where');
      }

      add((o['left'] as num?)?.toInt() ?? 0, strings[_lang]!['dir6']!);
      add((o['center'] as num?)?.toInt() ?? 0, strings[_lang]!['dir0']!);
      add((o['right'] as num?)?.toInt() ?? 0, strings[_lang]!['dir2']!);
    }
    if (parts.isEmpty) return strings[_lang]!['sceneNone']!;
    return strings[_lang]!['sceneIntro']!
        .replaceAll('{items}', parts.join(', '));
  }

  // Take a photo, send it to the backend (YOLO), speak what is around.
  Future<void> _describeSurroundings() async {
    if (_demoData) {
      // Demo mode: no camera or backend needed, uses a made-up scene.
      final demo = <Map<String, dynamic>>[
        {'label': 'person', 'left': 0, 'center': 2, 'right': 1},
        {'label': 'bench', 'left': 0, 'center': 0, 'right': 1},
      ];
      final demoMsg = _sceneMessage(demo);
      _log(demoMsg);
      _speak(demoMsg);
      _sendEvent('scene_description', 'scene', demoMsg);
      return;
    }
    _speak(_mt('photo'));
    String msg;
    try {
      final bytes = await _autoPhoto();
      if (bytes == null) {
        _speak(strings[_lang]!['noPhoto']!);
        return;
      }
      final req =
          http.MultipartRequest('POST', Uri.parse('$describeUrl/describe'));
      req.files.add(
          http.MultipartFile.fromBytes('file', bytes, filename: 'scene.jpg'));
      final streamed = await req.send().timeout(const Duration(seconds: 30));
      final res = await http.Response.fromStream(streamed);
      if (res.statusCode != 200) throw Exception('HTTP ${res.statusCode}');
      final d = jsonDecode(res.body) as Map<String, dynamic>;
      final objects = (d['objects'] as List).cast<Map<String, dynamic>>();
      msg = _sceneMessage(objects);
    } catch (e) {
      msg = strings[_lang]!['sceneError']!;
    }
    if (!mounted) return;
    _earcon(msg == strings[_lang]!['sceneError']! ? 'error' : 'ok');
    _log(msg);
    _speak(msg);
    if (msg != strings[_lang]!['sceneError']!) {
      _sendEvent('scene_description', 'scene', msg);
    }
  }

  void _checkDanger() {
    // Cycles through the 3 levels so the demo is predictable.
    final level = _dangerStep % 3;
    _dangerStep++;
    _sendEvent('gestures', 'double_tap', 'danger check');
    const colors = [Color(0xFF12301F), Color(0xFF4A3510), Color(0xFF4A1414)];
    setState(() => _gestureBg = colors[level]);
    _vibrate(level);
    _earcon(levelKeys[level]);
    _speak(strings[_lang]![levelKeys[level]]!);
  }

  void _repeatLast() {
    _sendEvent('gestures', 'swipe_down', 'repeat last message');
    _speak(_lastSpoken.isEmpty ? strings[_lang]!['welcome']! : _lastSpoken);
  }

  void _swipeVertical(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (v.abs() < 200) return;
    if (v < 0) {
      _sendEvent('gestures', 'swipe_up', 'find amenity');
      _findAmenity(); // swipe up
    } else {
      _repeatLast(); // swipe down
    }
  }

  void _swipeLanguage(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    if (v.abs() < 200) return; // ignore tiny drags
    _sendEvent('gestures', v < 0 ? 'swipe_left' : 'swipe_right',
        'change language');
    _changeLang(v < 0 ? 1 : -1);
  }

  // ====================== LIVE JOURNEY SIMULATION ======================
  String _jt(String key) => journeyText[_lang]![key]!
      .replaceAll('{from}', _sn(_station))
      .replaceAll('{to}', _sn(_dest));

  bool _jOk(int run) => mounted && _simRunning && run == _simRun;

  void _jSet(String status, {String target = ''}) {
    if (!mounted) return;
    setState(() {
      _jStatus = status;
      _jTarget = target;
    });
  }

  Future<void> _jSay(String key) async {
    await _speak(_jt(key));
  }

  // The user "speaks" a command: shown as a bubble and reported to the dashboard.
  Future<void> _jUser(String key) async {
    final text = _jt(key);
    if (mounted) setState(() => _jBubble = text);
    _log('You: $text');
    _sendEvent('gestures', 'voice_command', text);
    await Future.delayed(const Duration(milliseconds: 1800));
  }

  Future<void> _jGo(String key, List<Offset> pts,
      {double speed = simSpeed}) async {
    final run = _simRun;
    await _jSay(key);
    if (!_jOk(run)) return;
    await _jWalk(pts, speed: speed);
  }

  Future<void> _jWalk(List<Offset> pts, {double speed = simSpeed}) async {
    final run = _simRun;
    if (mounted) setState(() => _jPath = pts);
    for (var i = 1; i < pts.length; i++) {
      final a = pts[i - 1];
      final b = pts[i];
      final len = (b - a).distance;
      final steps = (len / speed / 0.033).ceil().clamp(1, 100000).toInt();
      final heading = math.atan2(b.dy - a.dy, b.dx - a.dx);
      for (var s = 1; s <= steps; s++) {
        if (!_jOk(run)) return;
        await Future.delayed(const Duration(milliseconds: 33));
        final t = s / steps;
        _jMove(Offset(a.dx + (b.dx - a.dx) * t, a.dy + (b.dy - a.dy) * t),
            heading);
      }
    }
  }

  // Moves the user, finds the nearest beacon (simulated signal strength)
  // and works out the safe / caution / danger level on the platform.
  void _jMove(Offset p, double heading) {
    double bd = 1e9;
    Bcn? best;
    for (final b in stationBeacons) {
      final dx = p.dx - b.x;
      final dy = p.dy - b.y;
      final d = math.sqrt(dx * dx + dy * dy);
      if (d < bd) {
        bd = d;
        best = b;
      }
    }
    final nearest = best;
    final onPlatform = p.dy <= 22 && p.dx >= 20 && p.dx <= 110;
    final m = p.dy - stationEdgeY;
    final lv = !onPlatform ? 0 : (m < dangerM ? 2 : (m < cautionM ? 1 : 0));
    final oldLevel = _level;
    final changedBeacon = nearest != null && nearest.id != _jNearId;
    if (!mounted) return;
    setState(() {
      _jx = p.dx;
      _jy = p.dy;
      _jHeading = heading;
      _level = lv;
      if (nearest != null) {
        _jRssi =
            (-59 - 22 * (math.log(math.max(0.5, bd)) / math.ln10)).round();
        _jNearId = nearest.id;
        _jNearLabel = nearest.label;
      }
    });
    if (nearest != null && changedBeacon) {
      _vibrate(0);
      _sendEvent('positioning', 'zone_change', 'Now near ${nearest.label}');
    }
    if (lv != oldLevel) _jLevelChanged(lv, oldLevel);
  }

  void _jLevelChanged(int lv, int old) {
    if (lv < old) {
      if (lv == 0) {
        final msg = _jt('edgeFixed');
        _earcon('safe');
        _log(msg);
        _speak(msg, urgent: true);
      }
      return;
    }
    final msg = strings[_lang]![levelKeys[lv]]!;
    _vibrate(lv);
    _earcon(levelKeys[lv]);
    _log(msg);
    _speak(msg, urgent: true);
    _sendPosition();
    if (lv == 2 && DateTime.now().difference(_lastEdgeAlert).inSeconds >= 10) {
      _lastEdgeAlert = DateTime.now();
      _sendAlert('edge_proximity',
          'User is ${_distM().toStringAsFixed(1)}m from the platform edge.');
      _sendEvent('edge_safety', 'on_device', 'Edge warning (simulated drift)');
    }
  }

  Future<void> _jTrainArrives(int run) async {
    for (var i = 0; i <= 60; i++) {
      if (!_jOk(run)) return;
      await Future.delayed(const Duration(milliseconds: 40));
      if (mounted) setState(() => _trainX = -75 + 110 * i / 60);
    }
  }

  void _stopJourney() {
    _simRun++;
    _finishPending();
    _tts.stop();
    _player.stop();
    if (mounted) {
      setState(() {
        _simRunning = false;
        _jStatus = 'Stopped';
      });
    }
  }

  void _resetJourney() {
    _stopJourney();
    if (!mounted) return;
    setState(() {
      _jActive = false;
      _level = 0;
      _jx = 12;
      _jy = 60;
      _jHeading = -math.pi / 4;
      _jBubble = '';
      _jNearId = '';
      _jNearLabel = '';
      _jRssi = 0;
      _jTarget = '';
      _jPath = const [];
      _trainX = -80;
      _jStatus = 'Ready';
      _caption = 'Press Start journey.';
    });
  }

  Future<void> _runJourney() async {
    if (_simRunning) return;
    final run = ++_simRun;
    setState(() {
      _simRunning = true;
      _jActive = true;
      _level = 0;
      _jx = 12;
      _jy = 60;
      _jHeading = -math.pi / 4;
      _jBubble = '';
      _jNearId = '';
      _jNearLabel = '';
      _jRssi = 0;
      _trainX = -80;
      _jPath = const [];
      _jStatus = 'Starting';
      _jTarget = '';
    });
    _sendPosition();

    final steps = <Future<void> Function()>[
      () async {
        _jSet('Welcome');
        await _jSay('welcome');
      },
      () => _jUser('userTrain'),
      () async {
        _jSet('Planning route', target: 'platform');
        _sendEvent('train_info', 'train_announced',
            '$_dest local, platform 4, in 4 minutes');
        await _jSay('trainPlan');
      },
      () async {
        _jSet('Walking to platform 4', target: 'platform');
        _sendEvent('navigation', 'route_started', 'Entrance to platform 4');
        await _jGo('walk1',
            const [Offset(12, 60), Offset(24, 54), Offset(30, 47)]);
      },
      () => _jGo('stairsUp', const [Offset(30, 47), Offset(30, 40)],
          speed: 2.5),
      () => _jGo('bridge', const [Offset(30, 40), Offset(95, 40)]),
      () => _jGo('stairsDown', const [Offset(95, 40), Offset(95, 22)],
          speed: 2.5),
      () async {
        await _jGo('platform', const [Offset(95, 22), Offset(93, 16)],
            speed: 3);
        _sendEvent('navigation', 'arrived', 'Platform 4');
        _jSet('On platform 4');
        await _jSay('trainEta');
      },
      () => _jUser('userWater'),
      () async {
        _jSet('Finding water', target: 'water');
        _sendEvent('amenity_finder', 'amenity_requested', 'Water filter');
        await _jSay('waterGo');
        // The user drifts towards the track: the safety warnings fire.
        await _jWalk(const [Offset(93, 16), Offset(88, 15), Offset(84, 11)],
            speed: 4);
        await _jWalk(const [Offset(84, 11), Offset(80, 8.6)], speed: 2);
        await Future.delayed(const Duration(milliseconds: 3200));
        await _jWalk(const [Offset(80, 8.6), Offset(77, 13), Offset(75, 16)],
            speed: 2.5);
        _sendEvent('amenity_finder', 'amenity_reached', 'Water filter');
        _jSet('At the water filter');
        await _jSay('waterHere');
      },
      () => _jUser('userDiv'),
      () async {
        _jSet('Finding Divyangjan zone', target: 'divyang');
        _sendEvent('amenity_finder', 'amenity_requested', 'Divyangjan zone');
        await _jGo('divGo', const [Offset(75, 16), Offset(52, 16)]);
        _sendEvent('amenity_finder', 'amenity_reached', 'Divyangjan zone');
        _jSet('At the Divyangjan zone');
        await _jSay('divHere');
      },
      () => _jUser('userBench'),
      () async {
        _jSet('Finding benches', target: 'bench');
        _sendEvent('amenity_finder', 'amenity_requested', 'Benches');
        await _jGo('benchGo', const [Offset(52, 16), Offset(32, 16)]);
        _sendEvent('amenity_finder', 'amenity_reached', 'Benches');
        _jSet('At the benches');
        await _jSay('benchHere');
      },
      () async {
        _jSet('Train arriving');
        _vibrate(1);
        _sendEvent('train_info', 'train_arrived', 'Churchgate slow, platform 4');
        _jTrainArrives(run);
        await _jSay('trainArriving');
        await Future.delayed(const Duration(milliseconds: 1500));
      },
      () async {
        _jSet('Boarding the train');
        _sendEvent('navigation', 'boarding', 'User boards the train');
        _vibrate(1);
        await _jSay('board');
        await Future.delayed(const Duration(milliseconds: 1500));
        _jSet('On the train');
        await _jSay('onTrain');
        await Future.delayed(const Duration(milliseconds: 2500));
        // Next-stop alerts: each station on the way is announced.
        for (final stop in _stopsBetween()) {
          if (!_jOk(run)) return;
          _jSet('Next stop: $stop');
          _sendEvent('navigation', 'next_stop', 'Next stop $stop');
          _vibrate(0);
          await _speak(_jt('nextStop').replaceAll('{stop}', _sn(stop)));
          await Future.delayed(const Duration(milliseconds: 2000));
        }
        _jSet('Arriving at $_dest');
        _sendEvent('navigation', 'alighting', 'Next stop $_dest');
        await _jSay('alight');
      },
      () async {
        _jSet('Journey complete');
        _sendEvent('navigation', 'arrived', 'Journey complete');
        await _jSay('end');
      },
    ];

    for (final st in steps) {
      if (!_jOk(run)) return;
      await st();
    }
    if (_jOk(run) && mounted) setState(() => _simRunning = false);
  }

  // ====================== UI ======================
  @override
  Widget build(BuildContext context) {
    if (_stage != 'home') {
      return Scaffold(
        backgroundColor: Colors.white,
        body: _buildOnboarding(),
      );
    }
    final bodies = <Widget Function()>[
      _buildJourney,
      _buildDashboard,
      _buildSettings,
    ];
    return Scaffold(
      backgroundColor: _gestureMode
          ? (_highContrast ? Colors.black : _gestureBg)
          : const Color(0xFF10151C),
      body: _gestureMode ? _buildGestureMode() : bodies[_tab](),
      bottomNavigationBar: _gestureMode
          ? null
          : NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (i) => setState(() => _tab = i),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.route_outlined),
                  selectedIcon: Icon(Icons.route),
                  label: 'Journey',
                ),
                NavigationDestination(
                  icon: Icon(Icons.touch_app_outlined),
                  selectedIcon: Icon(Icons.touch_app),
                  label: 'Assist',
                ),
                NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  selectedIcon: Icon(Icons.settings),
                  label: 'Settings',
                ),
              ],
            ),
    );
  }

  // ====================== JOURNEY SCREEN ======================
  Widget _pill(String text, Color color) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold)),
      );

  Widget _infoChip(IconData icon, String text) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: const Color(0xFF1B2330),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: Colors.white70),
            const SizedBox(width: 6),
            Flexible(child: Text(text, style: const TextStyle(fontSize: 13))),
          ],
        ),
      );

  Widget _bubble(String text, {required bool user}) => Align(
        alignment: user ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 560),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: user ? const Color(0xFF2563EB) : const Color(0xFF1B2330),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(user ? Icons.mic : Icons.volume_up, size: 18),
              const SizedBox(width: 8),
              Flexible(
                child: Text(text,
                    style: const TextStyle(fontSize: 16, height: 1.35)),
              ),
            ],
          ),
        ),
      );

  Widget _buildJourney() {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF1E3A8A), Color(0xFF0EA5E9)],
                    ),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.train, size: 34),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('Live journey',
                                style: TextStyle(
                                    fontSize: 22, fontWeight: FontWeight.bold)),
                            Text('$_station to $_dest  -  template layout',
                                style: TextStyle(
                                    fontSize: 13, color: Colors.white70)),
                          ],
                        ),
                      ),
                      _pill(levelLabels[_level], levelColors[_level]),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  decoration: BoxDecoration(
                    color: const Color(0xFF0E141C),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: Colors.white12),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: AspectRatio(
                      aspectRatio: worldW / worldH,
                      child: Semantics(
                       label: 'Station map. ${_jStatus}. Nearest beacon: ${_jNearLabel.isEmpty ? 'none yet' : _jNearLabel}. Safety level ${levelLabels[_level]}.',
                       image: true,
                       child: CustomPaint(
                        painter: _JourneyPainter(
                          anim: _pulseCtrl,
                          ux: _jx,
                          uy: _jy,
                          heading: _jHeading,
                          level: _level,
                          nearId: _jNearId,
                          target: _jTarget,
                          path: _jPath,
                          trainX: _trainX,
                        ),
                       ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _infoChip(Icons.flag, _jStatus),
                    _infoChip(
                      Icons.sensors,
                      _jNearLabel.isEmpty
                          ? 'Beacons: searching'
                          : '$_jNearLabel  |  $_jRssi dBm',
                    ),
                    _infoChip(Icons.vibration, 'Haptics: ${levelLabels[_level]}'),
                  ],
                ),
                const SizedBox(height: 12),
                if (_jBubble.isNotEmpty) _bubble(_jBubble, user: true),
                _bubble(_caption, user: false),
                const SizedBox(height: 4),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _simRunning ? _stopJourney : _runJourney,
                      icon: Icon(_simRunning ? Icons.stop : Icons.play_arrow),
                      label: Text(_simRunning ? 'Stop' : 'Start journey'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _listenCommand,
                      icon: Icon(_listening ? Icons.mic : Icons.mic_none),
                      label: Text(_listening ? 'Listening...' : 'Speak a command'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _resetJourney,
                      icon: const Icon(Icons.restart_alt),
                      label: const Text('Reset'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('ALL FEATURES',
                          style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 1.5,
                              color: Colors.white54)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: _describeSurroundings,
                            icon: const Icon(Icons.photo_camera),
                            label: const Text("What's around me"),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _nextTrains,
                            icon: const Icon(Icons.train),
                            label: const Text('Next trains'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _findAmenity,
                            icon: const Icon(Icons.water_drop),
                            label: const Text('Find water / bench / food'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: _listenCommand,
                            icon: Icon(_listening ? Icons.mic : Icons.mic_none),
                            label: Text(_listening ? 'Listening...' : 'Voice command'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () => _changeLang(1),
                            icon: const Icon(Icons.translate),
                            label: Text('Language: ${_lang.toUpperCase()}'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () => setState(() => _gestureMode = true),
                            icon: const Icon(Icons.touch_app),
                            label: const Text('User mode'),
                          ),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFC62828)),
                            onPressed: _sos,
                            icon: const Icon(Icons.sos),
                            label: const Text('SOS'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                _card(
                  child: const Text(
                    'How it works: indoors, GPS is not accurate enough, so small '
                    'Bluetooth beacons along the route tell the phone where the user '
                    'is (the strongest signal is the nearest beacon). The camera is used '
                    'separately for people, objects and the platform edge. In this '
                    'simulation the beacon signals are simulated, and the platform '
                    'layout is a demo, not the real station plan.',
                    style: TextStyle(color: Colors.white70, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ====================== SETTINGS SCREEN ======================
  Widget _buildSettings() {
    final vs = _voicesFor(_lang);
    final current = _voiceName[_lang];
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: const Text('Settings',
                      style: TextStyle(
                          fontSize: 28, fontWeight: FontWeight.bold)),
                ),
                const SizedBox(height: 12),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('ACCOUNT',
                          style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 1.2,
                              color: Colors.white54)),
                      const SizedBox(height: 8),
                      Text(_name.isEmpty ? 'Signed in' : _name,
                          style: const TextStyle(
                              fontSize: 20, fontWeight: FontWeight.bold)),
                      if (_phone.length == 10)
                        Text('+91 XXXXXX${_phone.substring(6)}'),
                      Text(_ecPhone.isEmpty
                          ? 'No emergency contact'
                          : 'Emergency contact: $_ecName  +91 $_ecPhone'),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        value: _station,
                        isExpanded: true,
                        decoration:
                            const InputDecoration(labelText: 'My station'),
                        items: [
                          for (final st in stationNative.keys)
                            DropdownMenuItem(value: st, child: Text(st)),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() => _station = v);
                            _savePrefs();
                          }
                        },
                      ),
                      const SizedBox(height: 10),
                      OutlinedButton.icon(
                        onPressed: () async {
                          if (await _askPin()) _signOut();
                        },
                        icon: const Icon(Icons.logout),
                        label: const Text('Sign out'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('LANGUAGE',
                          style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 1.5,
                              color: Colors.white54)),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final code in langOrder)
                            ChoiceChip(
                              label: Text(langLabels[code]!),
                              selected: _lang == code,
                              onSelected: (_) => _setLang(code),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('VOICE',
                          style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 1.5,
                              color: Colors.white54)),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: _neural,
                        onChanged: (v) => setState(() => _neural = v),
                        title: const Text('Natural voice (from photo server)'),
                        subtitle: const Text(
                            'Much clearer Hindi and Marathi. Falls back to the device voice automatically.'),
                      ),
                      const SizedBox(height: 4),
                      const Text('Device voice (used when natural voice is off)',
                          style: TextStyle(color: Colors.white70)),
                      DropdownButton<String>(
                        isExpanded: true,
                        value: vs.any((v) => v['name'] == current)
                            ? current
                            : null,
                        hint: const Text('Default voice'),
                        items: [
                          for (final v in vs)
                            DropdownMenuItem<String>(
                              value: v['name'],
                              child: Text('${v['name']} (${v['locale']})',
                                  overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (n) {
                          if (n != null) setState(() => _voiceName[_lang] = n);
                        },
                      ),
                      Row(
                        children: [
                          const SizedBox(width: 90, child: Text('Speed')),
                          Expanded(
                            child: Slider(
                              min: 0.3,
                              max: 0.7,
                              value: _rate,
                              onChanged: (v) => setState(() => _rate = v),
                            ),
                          ),
                        ],
                      ),
                      Row(
                        children: [
                          const SizedBox(width: 90, child: Text('Pitch')),
                          Expanded(
                            child: Slider(
                              min: 0.8,
                              max: 1.3,
                              value: _pitch,
                              onChanged: (v) => setState(() => _pitch = v),
                            ),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: () => _speak(strings[_lang]!['welcome']!),
                            icon: const Icon(Icons.volume_up),
                            label: const Text('Test voice'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _loadVoices,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Refresh voices'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                _card(
                  child: Column(
                    children: [
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: _demoData,
                        onChanged: (v) => setState(() => _demoData = v),
                        title: const Text('Demo data (no camera or server needed)'),
                        subtitle: const Text(
                            'Turn OFF to use the camera for photo description and signs.'),
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: _sounds,
                        onChanged: (v) => setState(() => _sounds = v),
                        title: const Text('Sound cues for safe / caution / danger'),
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: _highContrast,
                        onChanged: (v) => setState(() => _highContrast = v),
                        title: const Text('High contrast (black and yellow)'),
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: _shakeSos,
                        onChanged: (v) => setState(() => _shakeSos = v),
                        title: const Text('Shake phone 3 times = SOS'),
                      ),
                    ],
                  ),
                ),
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('CONNECTIONS',
                          style: TextStyle(
                              fontSize: 11,
                              letterSpacing: 1.5,
                              color: Colors.white54)),
                      const SizedBox(height: 6),
                      Text('Dashboard backend: $dashboardUrl',
                          style: const TextStyle(color: Colors.white70)),
                      Text('Photo + voice server: $describeUrl',
                          style: const TextStyle(color: Colors.white70)),
                      const SizedBox(height: 8),
                      FilledButton.tonalIcon(
                        onPressed: _testConnections,
                        icon: const Icon(Icons.wifi_tethering),
                        label: const Text('Test connections'),
                      ),
                      if (_connStatus.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(_connStatus),
                        ),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => setState(() => _gestureMode = true),
                  icon: const Icon(Icons.touch_app),
                  label: const Text('Open User mode (blind-user screen)'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }



  Widget _card({required Widget child}) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1B2330),
        borderRadius: BorderRadius.circular(16),
      ),
      child: child,
    );
  }

  Widget _hapticBars() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < 3; i++)
          Container(
            margin: const EdgeInsets.only(left: 4),
            width: 10,
            height: 10.0 + i * 9,
            decoration: BoxDecoration(
              color: i <= _level ? levelColors[_level] : Colors.white24,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
      ],
    );
  }

  Widget _amenityMarker(String id) {
    final selected = _selected == id;
    return Container(
      width: 36,
      height: 36,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: const Color(0xFF263445),
        border: Border.all(
          color: selected ? Colors.amber : Colors.white24,
          width: selected ? 3 : 1,
        ),
      ),
      child: Text(amenityEmoji[id]!, style: const TextStyle(fontSize: 18)),
    );
  }

  Widget _userDot() {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: levelColors[_level],
        border: Border.all(color: Colors.white, width: 3),
      ),
      child: const Icon(Icons.person, size: 16, color: Colors.white),
    );
  }

  Widget _buildMap() {
    return AspectRatio(
      aspectRatio: 2.2,
      child: LayoutBuilder(
        builder: (context, c) {
          final w = c.maxWidth;
          final h = c.maxHeight;
          final dangerH = h * (1 - edgeY) * (dangerM / platformDepthM);
          final cautionH = h * (1 - edgeY) * (cautionM / platformDepthM);
          return GestureDetector(
            onTapDown: (d) => _dragTo(d.localPosition, w, h),
            // vertical + horizontal drags (not pan) so the dot wins over page scrolling on phones
            onVerticalDragUpdate: (d) => _dragTo(d.localPosition, w, h),
            onHorizontalDragUpdate: (d) => _dragTo(d.localPosition, w, h),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Container(color: const Color(0xFF3A4452)),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: h * edgeY,
                    child: Container(
                      color: const Color(0xFF222222),
                      alignment: Alignment.center,
                      child: const Text(
                        'RAILWAY TRACK',
                        style: TextStyle(color: Colors.white38, letterSpacing: 4),
                      ),
                    ),
                  ),
                  Positioned(
                    top: h * edgeY,
                    left: 0,
                    right: 0,
                    height: cautionH,
                    child: Container(color: const Color(0x33EF6C00)),
                  ),
                  Positioned(
                    top: h * edgeY,
                    left: 0,
                    right: 0,
                    height: dangerH,
                    child: Container(color: const Color(0x55C62828)),
                  ),
                  Positioned(
                    top: h * edgeY - 3,
                    left: 0,
                    right: 0,
                    height: 6,
                    child: Container(color: Colors.amber),
                  ),
                  for (final id in amenityIds)
                    Positioned(
                      left: amenityPoints[id]!.dx * w - 18,
                      top: amenityPoints[id]!.dy * h - 18,
                      child: _amenityMarker(id),
                    ),
                  Positioned(
                    left: _ux * w - 15,
                    top: _uy * h - 15,
                    child: _userDot(),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildDashboard() {
    final edge = _edgeMetres(_uy);
    final edgeText = (edge < 0 ? 0.0 : edge).toStringAsFixed(1);
    final dl = _trainDelay;

    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ---- header ----
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'RailSetu',
                        style: TextStyle(
                            fontSize: 30, fontWeight: FontWeight.bold),
                      ),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () => setState(() => _gestureMode = true),
                      icon: const Icon(Icons.touch_app),
                      label: const Text('User mode'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // ---- live status ----
                _card(
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 8),
                        decoration: BoxDecoration(
                          color: levelColors[_level],
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          levelLabels[_level],
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          '$edgeText m from platform edge',
                          style: const TextStyle(fontSize: 16),
                        ),
                      ),
                      _hapticBars(),
                    ],
                  ),
                ),

                // ---- map ----
                Semantics(
                  label:
                      'Practice map. The user is $edgeText metres from the platform edge. Safety level ${levelLabels[_level]}.',
                  child: _buildMap(),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Drag the dot (or tap the map) to move the user. Warnings are spoken and vibrated automatically.',
                  style: TextStyle(color: Colors.white54, fontSize: 12),
                ),
                const SizedBox(height: 12),

                // ---- walkthrough controls ----
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _walking ? null : _playWalkthrough,
                      icon: const Icon(Icons.play_arrow),
                      label: Text(_walking ? 'Playing...' : 'Play walkthrough'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _resetDemo,
                      icon: const Icon(Icons.restart_alt),
                      label: const Text('Reset'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _describeSurroundings,
                      icon: const Icon(Icons.photo_camera),
                      label: const Text("What's around me"),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _nextTrains,
                      icon: const Icon(Icons.train),
                      label: const Text('Next trains'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _listenCommand,
                      icon: Icon(_listening ? Icons.mic : Icons.mic_none),
                      label: Text(_listening ? 'Listening...' : 'Voice command'),
                    ),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFC62828)),
                      onPressed: _sos,
                      icon: const Icon(Icons.sos),
                      label: const Text('SOS'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // ---- spoken guidance ----
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'SPOKEN GUIDANCE',
                        style: TextStyle(
                            fontSize: 11,
                            letterSpacing: 1.5,
                            color: Colors.white54),
                      ),
                      const SizedBox(height: 6),
                      Text(_caption,
                          style: const TextStyle(fontSize: 20, height: 1.35)),
                    ],
                  ),
                ),

                // ---- language ----
                _card(
                  child: Row(
                    children: [
                      const Text('Language', style: TextStyle(fontSize: 14)),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Wrap(
                          spacing: 8,
                          children: [
                            for (final code in langOrder)
                              ChoiceChip(
                                label: Text(langLabels[code]!),
                                selected: _lang == code,
                                onSelected: (_) => _setLang(code),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                // ---- amenity finder ----
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'FIND AN AMENITY',
                        style: TextStyle(
                            fontSize: 11,
                            letterSpacing: 1.5,
                            color: Colors.white54),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final id in amenityIds)
                            FilledButton.tonal(
                              onPressed: () => _announceAmenity(id),
                              child: Text(
                                  '${amenityEmoji[id]}  ${strings['en']!['am_$id']}'),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),

                // ---- train status ----
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'LIVE TRAIN STATUS',
                        style: TextStyle(
                            fontSize: 11,
                            letterSpacing: 1.5,
                            color: Colors.white54),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          SizedBox(
                            width: 130,
                            child: TextField(
                              controller: _trainCtrl,
                              keyboardType: TextInputType.number,
                              decoration: const InputDecoration(
                                labelText: 'Train no.',
                                isDense: true,
                                border: OutlineInputBorder(),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          FilledButton(
                            onPressed: _trainStatus,
                            child: const Text('Check status'),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton(
                            onPressed: () {
                              setState(() => _demoDelayed = !_demoDelayed);
                              _trainStatus();
                            },
                            child: Text(
                                _demoDelayed ? 'Clear delay' : 'Simulate delay'),
                          ),
                        ],
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: _demoData,
                        onChanged: (v) => setState(() => _demoData = v),
                        title: const Text('Use demo data (no backend needed)'),
                      ),
                      SwitchListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: _shakeSos,
                        onChanged: (v) => setState(() => _shakeSos = v),
                        title: const Text('Shake phone 3 times = SOS'),
                      ),
                      if (_trainName.isNotEmpty || _trainFailed)
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                _trainFailed ? 'Could not reach backend' : _trainName,
                                style: const TextStyle(
                                    fontSize: 16, fontWeight: FontWeight.w600),
                              ),
                            ),
                            if (!_trainFailed && dl != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 12, vertical: 6),
                                decoration: BoxDecoration(
                                  color: dl <= 0
                                      ? const Color(0xFF2E7D32)
                                      : const Color(0xFFC62828),
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: Text(
                                  dl <= 0 ? 'ON TIME' : '$dl MIN LATE',
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold),
                                ),
                              ),
                          ],
                        ),
                    ],
                  ),
                ),

                // ---- event log ----
                _card(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'EVENT LOG',
                        style: TextStyle(
                            fontSize: 11,
                            letterSpacing: 1.5,
                            color: Colors.white54),
                      ),
                      const SizedBox(height: 6),
                      if (_logs.isEmpty)
                        const Text('Events will appear here.',
                            style: TextStyle(color: Colors.white38))
                      else
                        for (final line in _logs)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Text(line,
                                style: const TextStyle(
                                    fontSize: 13, color: Colors.white70)),
                          ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // Full-screen User mode: the interface a blind user would use.
  // With TalkBack/VoiceOver on, the screen reader takes over raw gestures,
  // so every action is also offered in the screen reader's actions menu.
  Widget _buildGestureMode() {
    final fg = _highContrast ? Colors.yellow : Colors.white;
    return Semantics(
      container: true,
      excludeSemantics: true,
      label: 'RailSetu. Double tap to hear your surroundings. '
          'Open the actions menu for more: instructions, voice command, '
          'next trains, find amenity, check for danger and S O S.',
      onTap: _whatsAround,
      onLongPress: _trainLongPress,
      customSemanticsActions: {
        CustomSemanticsAction(label: 'Instructions'): _speakHelp,
        CustomSemanticsAction(label: 'Voice command'): _listenCommand,
        CustomSemanticsAction(label: 'Next trains'): _trainLongPress,
        CustomSemanticsAction(label: 'Find amenity'): _findAmenity,
        CustomSemanticsAction(label: 'Check for danger'): _checkDanger,
        CustomSemanticsAction(label: 'Send SOS'): _sos,
        CustomSemanticsAction(label: 'Next language'): () => _changeLang(1),
        CustomSemanticsAction(label: 'Previous language'): () =>
            _changeLang(-1),
        CustomSemanticsAction(label: 'Repeat last message'): _repeatLast,
        CustomSemanticsAction(label: 'Toggle high contrast'): _toggleContrast,
        CustomSemanticsAction(label: 'Open developer view'): () =>
            _openDeveloper,
      },
      child: Listener(
        // Two fingers held for ~1.2 seconds = SOS
        onPointerDown: (e) {
          _pointers.add(e.pointer);
          if (_pointers.length >= 2) {
            _sosTimer ??= Timer(const Duration(milliseconds: 1200), _sos);
          }
        },
        onPointerUp: (e) {
          _pointers.remove(e.pointer);
          if (_pointers.length < 2) {
            _sosTimer?.cancel();
            _sosTimer = null;
          }
        },
        onPointerCancel: (e) {
          _pointers.remove(e.pointer);
          if (_pointers.length < 2) {
            _sosTimer?.cancel();
            _sosTimer = null;
          }
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _whatsAround,
          onDoubleTap: _checkDanger,
          onLongPress: _trainLongPress,
          onHorizontalDragEnd: _swipeLanguage,
          onVerticalDragEnd: _swipeVertical,
          child: SizedBox.expand(
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.train, size: 30, color: fg),
                            const SizedBox(width: 10),
                            Text('RailSetu',
                                style: TextStyle(
                                    fontSize: 32,
                                    fontWeight: FontWeight.bold,
                                    color: fg)),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Chip(label: Text(langLabels[_lang]!)),
                      ],
                    ),
                    Column(
                      children: [
                        Container(
                          width: 130,
                          height: 130,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                                color: levelColors[_level], width: 8),
                          ),
                          child: Icon(
                            _listening ? Icons.mic : Icons.hearing,
                            size: 56,
                            color: fg,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(levelLabels[_level],
                            style: TextStyle(
                                fontSize: 18,
                                letterSpacing: 2,
                                color: levelColors[_level])),
                        const SizedBox(height: 16),
                        Text(
                          _caption,
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 28, height: 1.35, color: fg),
                        ),
                      ],
                    ),
                    Column(
                      children: [
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(84),
                              backgroundColor: const Color(0xFF1A56DB),
                              foregroundColor: Colors.white,
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(22)),
                              textStyle: const TextStyle(
                                  fontSize: 24, fontWeight: FontWeight.bold)),
                          onPressed: _whatsAround,
                          icon: const Icon(Icons.photo_camera, size: 34),
                          label: const Text("What's around me"),
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 12,
                          runSpacing: 12,
                          children: [
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  minimumSize: const Size(150, 64),
                                  textStyle: const TextStyle(fontSize: 18)),
                              onPressed: _listenCommand,
                              icon: Icon(_listening ? Icons.mic : Icons.mic_none),
                              label: Text(_listening ? 'Listening...' : 'Voice'),
                            ),
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                  minimumSize: const Size(150, 64),
                                  textStyle: const TextStyle(fontSize: 18)),
                              onPressed: () => _readNews(''),
                              icon: const Icon(Icons.newspaper),
                              label: const Text('News'),
                            ),
                            FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                  minimumSize: const Size(150, 64),
                                  textStyle: const TextStyle(fontSize: 18)),
                              onPressed: _speakHelp,
                              icon: const Icon(Icons.help_outline),
                              label: const Text('Instructions'),
                            ),
                            FilledButton.icon(
                              style: FilledButton.styleFrom(
                                  minimumSize: const Size(150, 64),
                                  backgroundColor: const Color(0xFFC62828),
                                  textStyle: const TextStyle(fontSize: 18)),
                              onPressed: _sos,
                              icon: const Icon(Icons.sos),
                              label: const Text('SOS'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Tap: around me  |  Double tap: danger check  |  Long press: trains\n'
                          'Swipe up: amenities  |  Swipe down: repeat  |  Swipe sideways: language\n'
                          'Two fingers 1 second or shake 3 times: SOS',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 12,
                              color: _highContrast
                                  ? Colors.yellow
                                  : Colors.white54),
                        ),
                        TextButton.icon(
                          onPressed: _openDeveloper,
                          icon: const Icon(Icons.dashboard, size: 18),
                          label: const Text('Demo and developer view'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ====================== JOURNEY MAP DRAWING ======================
void _label(Canvas c, String text, Offset at, double fs, Color color) {
  final tp = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(fontSize: fs, color: color, fontWeight: FontWeight.w600),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(c, at - Offset(tp.width / 2, tp.height / 2));
}

class _JourneyPainter extends CustomPainter {
  _JourneyPainter({
    required this.anim,
    required this.ux,
    required this.uy,
    required this.heading,
    required this.level,
    required this.nearId,
    required this.target,
    required this.path,
    required this.trainX,
  }) : super(repaint: anim);

  final Animation<double> anim;
  final double ux;
  final double uy;
  final double heading;
  final double trainX;
  final int level;
  final String nearId;
  final String target;
  final List<Offset> path;

  @override
  void paint(Canvas c, Size size) {
    final s = math.min(size.width / worldW, size.height / worldH);
    final ox = (size.width - worldW * s) / 2;
    final oy = (size.height - worldH * s) / 2;
    Offset pt(double x, double y) => Offset(ox + x * s, oy + y * s);
    Rect rc(double x, double y, double w, double h) =>
        Rect.fromLTWH(ox + x * s, oy + y * s, w * s, h * s);
    Paint fill(int argb) => Paint()..color = Color(argb);
    final fs = math.max(8.0, s * 2.6);
    final t = anim.value;

    // track
    c.drawRect(rc(0, 0, worldW, 8), fill(0xFF161B22));
    final rail = Paint()
      ..color = const Color(0xFF64748B)
      ..strokeWidth = s * 0.35;
    c.drawLine(pt(0, 2.8), pt(worldW, 2.8), rail);
    c.drawLine(pt(0, 5.4), pt(worldW, 5.4), rail);
    _label(c, 'TRACK', pt(8, 4.1), fs * 0.9, Colors.white30);

    // train
    if (trainX > -79) {
      c.drawRRect(
        RRect.fromRectAndRadius(
            rc(trainX, 1.0, 70, 6.0), Radius.circular(s * 1.2)),
        fill(0xFF2563EB),
      );
      for (var i = 0; i < 10; i++) {
        c.drawRect(rc(trainX + 3 + i * 6.6, 2.2, 4, 2.2), fill(0xFFBFDBFE));
      }
    }

    // platform 4 with the danger strip and yellow line
    c.drawRect(rc(20, 8, 90, 14), fill(0xFF2A3342));
    c.drawRect(rc(20, 8, 90, 2.2), fill(0x33FFB300));
    c.drawRect(rc(20, 8, 90, 1.0), fill(0x44FF3B30));
    c.drawRect(rc(20, 8, 90, 0.8), fill(0xFFFFC107));
    _label(c, 'PLATFORM 4', pt(100, 20.2), fs, Colors.white38);

    // ticket hall, bridge, stairs
    c.drawRRect(
      RRect.fromRectAndRadius(rc(5, 47, 36, 19), Radius.circular(s)),
      fill(0xFF222B38),
    );
    _label(c, 'Ticket hall', pt(14, 64.5), fs, Colors.white38);
    _label(c, 'Entrance', pt(12, 68), fs * 0.9, Colors.white38);
    c.drawRect(rc(28, 37.5, 69, 5), fill(0xFF2F3A4B));
    _label(c, 'Foot overbridge', pt(63, 40), fs, Colors.white54);
    final stair = Paint()
      ..color = const Color(0xFF94A3B8)
      ..strokeWidth = s * 0.25;
    c.drawRect(rc(28, 42.5, 4, 4.5), fill(0xFF334155));
    for (var i = 0; i < 6; i++) {
      c.drawLine(pt(28, 42.8 + i * 0.75), pt(32, 42.8 + i * 0.75), stair);
    }
    c.drawRect(rc(93, 22, 4, 15.5), fill(0xFF334155));
    for (var i = 0; i < 20; i++) {
      c.drawLine(pt(93, 22.5 + i * 0.75), pt(97, 22.5 + i * 0.75), stair);
    }

    // amenities
    const am = {
      'water': Offset(75, 16),
      'divyang': Offset(52, 16),
      'bench': Offset(32, 16),
    };
    const ae = {'water': '💧', 'divyang': '♿', 'bench': '🪑'};
    const an = {
      'water': 'Water filter',
      'divyang': 'Divyangjan zone',
      'bench': 'Benches',
    };
    am.forEach((k, v) {
      final hot = target == k;
      if (k == 'divyang') {
        c.drawRRect(
          RRect.fromRectAndRadius(
              rc(v.dx - 6, v.dy - 4.5, 12, 9), Radius.circular(s)),
          fill(0x3322D3EE),
        );
      }
      c.drawCircle(pt(v.dx, v.dy), 2.7 * s, fill(hot ? 0xFF22C55E : 0xFF334155));
      _label(c, ae[k]!, pt(v.dx, v.dy), s * 3.0, Colors.white);
      _label(c, an[k]!, pt(v.dx, v.dy + 5.0), fs * 0.9, Colors.white70);
    });

    // beacons with signal ripples
    for (final b in stationBeacons) {
      final near = b.id == nearId;
      final centre = pt(b.x, b.y);
      c.drawCircle(centre, 0.9 * s, fill(near ? 0xFF22D3EE : 0xFF64748B));
      final rad = (near ? 1.5 + 5.5 * t : 1.2 + 2.0 * t) * s;
      final a = ((1 - t) * (near ? 200 : 60)).round();
      final ring = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = near ? 1.2 : 0.8
        ..color = Color.fromARGB(a, 34, 211, 238);
      c.drawCircle(centre, rad, ring);
    }

    // dashed route
    if (path.length > 1) {
      final route = Path()..moveTo(pt(path[0].dx, path[0].dy).dx, pt(path[0].dx, path[0].dy).dy);
      for (var i = 1; i < path.length; i++) {
        final q = pt(path[i].dx, path[i].dy);
        route.lineTo(q.dx, q.dy);
      }
      final dash = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.45
        ..color = const Color(0xAA38BDF8);
      for (final m in route.computeMetrics()) {
        var d = 0.0;
        while (d < m.length) {
          c.drawPath(m.extractPath(d, math.min(d + s * 1.2, m.length)), dash);
          d += s * 2.6;
        }
      }
    }

    // the user
    final lvColor = [
      const Color(0xFF22C55E),
      const Color(0xFFF59E0B),
      const Color(0xFFEF4444),
    ][level];
    final pos = pt(ux, uy);
    c.drawCircle(pos, 3.8 * s, Paint()..color = lvColor.withAlpha(70));
    c.drawCircle(pos, 2.0 * s, fill(0xFFFFFFFF));
    final outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = s * 0.5
      ..color = lvColor;
    c.drawCircle(pos, 2.0 * s, outline);
    final tip = pos + Offset(math.cos(heading), math.sin(heading)) * 3.6 * s;
    final left =
        pos + Offset(math.cos(heading + 2.3), math.sin(heading + 2.3)) * 1.7 * s;
    final right =
        pos + Offset(math.cos(heading - 2.3), math.sin(heading - 2.3)) * 1.7 * s;
    c.drawPath(
      Path()
        ..moveTo(tip.dx, tip.dy)
        ..lineTo(left.dx, left.dy)
        ..lineTo(right.dx, right.dy)
        ..close(),
      Paint()..color = lvColor,
    );
  }

  @override
  bool shouldRepaint(covariant _JourneyPainter old) => true;
}