<?php
function getLocalAccessToken(): string {
    $token = trim(shell_exec('gcloud auth print-access-token 2>/dev/null') ?? '');
    if ($token === '') {
        throw new RuntimeException('No gcloud access token found. Run: gcloud auth login');
    }
    return $token;
}

function getSecretLocally(string $projectNumber, string $secretName, string $version = 'latest'): string {
    $accessToken = getLocalAccessToken();
    $url = "https://secretmanager.googleapis.com/v1/projects/{$projectNumber}/secrets/{$secretName}/versions/{$version}:access";

    $ch = curl_init($url);
    curl_setopt_array($ch, [
        CURLOPT_HTTPHEADER     => ["Authorization: Bearer {$accessToken}"],
        CURLOPT_RETURNTRANSFER => true,
        CURLOPT_TIMEOUT        => 5,
    ]);
    $secretResp = curl_exec($ch);
    $secretCode = curl_getinfo($ch, CURLINFO_HTTP_CODE);
    curl_close($ch);

    if ($secretResp === false || $secretCode !== 200) {
        throw new RuntimeException("Failed to access secret (HTTP {$secretCode})");
    }

    $payload = json_decode($secretResp, true)['payload']['data'] ?? '';
    return trim(base64_decode($payload));
}

$projectId     = getenv('PROJECT_ID') ?: 'project-9a882b1e-c7f6-48c9-89f';
$projectNumber = getenv('PROJECT_NUMBER') ?: '831606258724';

echo "<img src='https://storage.googleapis.com/" . htmlspecialchars($projectId) . "/my-excellent-blog.png'>\n";

try {
    $dbPassword = getSecretLocally($projectNumber, 'blog-db-password');
    echo "Secret fetched cleanly into memory (" . strlen($dbPassword) . " chars)\n";
} catch (Throwable $e) {
    echo "Error: " . htmlspecialchars($e->getMessage()) . "\n";
}
?>
