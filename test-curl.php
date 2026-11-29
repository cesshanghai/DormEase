<?php
$c = curl_init('https://generativelanguage.googleapis.com/v1beta/models?key=REAL_KEY');
curl_setopt_array($c, [
    CURLOPT_RETURNTRANSFER => true,
    CURLOPT_TIMEOUT => 20,
    CURLOPT_VERBOSE => true,
]);
$out = curl_exec($c);
echo "\nRESULT: " . substr((string)$out, 0, 300) . "\n";
echo "ERROR: " . curl_error($c) . "\n";
echo "CURL VERSION: " . curl_version()['version'] . " / " . curl_version()['ssl_version'] . "\n";
