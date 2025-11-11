# Spotlight API Wallpaper Script
# 使用在线API获取Windows聚焦壁纸并设置为桌面背景

# Log function - defined first to be available everywhere
function Add-LogEntry($message) {
    $timestamp = Get-Date -Format "yyyy-MM-dd HH:mm:ss"
    $logLine = "[$timestamp] $message"
    Write-Host $logLine
    try {
        # Ensure log directory exists
        $logDir = Split-Path -Parent $logFile
        if (-not (Test-Path -Path $logDir)) {
            New-Item -Path $logDir -ItemType Directory -Force | Out-Null
        }
        $logLine | Add-Content -Path $logFile -ErrorAction SilentlyContinue
    } catch {
        # Silently continue if logging fails
    }
}

Write-Host "Starting Spotlight API Wallpaper Script..."
Add-LogEntry -message "Script started"

# Configuration
$saveFolder = "D:\TD\Pictures\SpotlightWallpapers"
$today = Get-Date -Format "yyyyMMdd"
$imageNameBase = "spot_api_"
$logFile = "$PSScriptRoot\spotlight_api_wallpaper_log.txt"
$apiUrl = "https://api.qzink.me/spotlight"
$maxRetries = 3
$retryDelay = 10 # seconds
$minFileSize = 1MB # Minimum file size to consider valid
$retentionDays = 30 # Days to keep old wallpapers

# Ensure save folder exists
if (-not (Test-Path -Path $saveFolder)) {
    try {
        New-Item -Path $saveFolder -ItemType Directory -Force | Out-Null
        Write-Host "Created wallpaper save directory: $saveFolder"
        Add-LogEntry -message "Created wallpaper save directory: $saveFolder"
    } catch {
        Write-Host "Error creating directory: $($_.Exception.Message)"
        Add-LogEntry -message "Error creating directory: $($_.Exception.Message)"
    }
}

# Function to clean up old wallpapers
function Cleanup-OldWallpapers {
    try {
        $cutoffDate = (Get-Date).AddDays(-$retentionDays)
        $oldFiles = Get-ChildItem -Path $saveFolder -File -Recurse:$false | Where-Object { $_.LastWriteTime -lt $cutoffDate }
        
        if ($oldFiles.Count -gt 0) {
            Write-Host "Cleaning up $($oldFiles.Count) old wallpapers..."
            Add-LogEntry -message "Cleaning up $($oldFiles.Count) wallpapers older than $retentionDays days"
            
            foreach ($file in $oldFiles) {
                try {
                    Remove-Item -Path $file.FullName -Force
                } catch {
                    Add-LogEntry -message "Error deleting $($file.FullName): $($_.Exception.Message)"
                }
            }
        } else {
            Write-Host "No wallpapers to clean up."
        }
    } catch {
        Write-Host "Error during cleanup: $($_.Exception.Message)"
        Add-LogEntry -message "Error during cleanup: $($_.Exception.Message)"
    }
}

# Function to download image with retry mechanism
function Download-ImageWithRetry {
    param(
        [string]$url,
        [string]$outputPath,
        [int]$maxRetries = 3,
        [int]$retryDelay = 10
    )
    
    $retryCount = 0
    $success = $false
    
    while (-not $success -and $retryCount -lt $maxRetries) {
        try {
            Write-Host "Downloading image from $url (Attempt $($retryCount + 1))..."
            
            # Use WebClient for better error handling
            $webClient = New-Object System.Net.WebClient
            $webClient.DownloadFile($url, $outputPath)
            $webClient.Dispose()
            
            # Verify the file was downloaded successfully
            if (Test-Path -Path $outputPath) {
                $fileInfo = Get-Item -Path $outputPath
                if ($fileInfo.Length -gt 0) {
                    $success = $true
                    Write-Host "Successfully downloaded image to $outputPath (Size: $([math]::Round($fileInfo.Length / 1MB, 2)) MB)"
                    Add-LogEntry -message "Successfully downloaded image to $outputPath"
                    return $true
                } else {
                    Write-Host "Downloaded file is empty. Retrying..."
                    Add-LogEntry -message "Downloaded file is empty"
                    Remove-Item -Path $outputPath -Force -ErrorAction SilentlyContinue
                }
            } else {
                Write-Host "File was not created. Retrying..."
                Add-LogEntry -message "File was not created after download attempt"
            }
        } catch {
            Write-Host "Error downloading image: $($_.Exception.Message). Retrying in $retryDelay seconds..."
            Add-LogEntry -message "Error downloading image: $($_.Exception.Message)"
        }
        
        $retryCount++
        if ($retryCount -lt $maxRetries) {
            Start-Sleep -Seconds $retryDelay
        }
    }
    
    if (-not $success) {
        Write-Host "Failed to download image after $maxRetries attempts"
        Add-LogEntry -message "Failed to download image after $maxRetries attempts"
        return $false
    }
}

# Function to set Windows desktop wallpaper
function Set-Wallpaper {
    param(
        [string]$imagePath
    )
    
    try {
        # Check if image exists
        if (-not (Test-Path -Path $imagePath)) {
            Write-Host "Error: Image file not found at $imagePath"
            Add-LogEntry -message "Error: Image file not found at $imagePath"
            return $false
        }
        
        # Set wallpaper using Windows API
        $wallpaperStyle = 10  # 10 = Fill
        $tileWallpaper = 0    # 0 = No tiling
        
        # Update registry to set wallpaper
        Set-ItemProperty -Path "HKCU:\Control Panel\Desktop" -Name "WallpaperStyle" -Value $wallpaperStyle
        Set-ItemProperty -Path "HKCU:\Control Panel\Desktop" -Name "TileWallpaper" -Value $tileWallpaper
        Set-ItemProperty -Path "HKCU:\Control Panel\Desktop" -Name "Wallpaper" -Value $imagePath
        
        # Set wallpaper using user32.dll
        Add-Type -TypeDefinition @"
        using System;
        using System.Runtime.InteropServices;
        public class Wallpaper {
            [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
            public static extern int SystemParametersInfo(int uAction, int uParam, string lpvParam, int fuWinIni);
        }
"@
        
        # Call the Win32 API to update the desktop
        [Wallpaper]::SystemParametersInfo(20, 0, $imagePath, 3)
        
        # Force desktop refresh to ensure wallpaper changes are visible
        Add-Type -AssemblyName System.Windows.Forms
        [System.Windows.Forms.SendKeys]::SendWait("{F5}")
        
        return $true
    } catch {
        Write-Host "Error setting wallpaper: $($_.Exception.Message)"
        Add-LogEntry -message "Error setting wallpaper: $($_.Exception.Message)"
        return $false
    }
}

# Function to get Spotlight wallpaper from API
function Get-SpotlightWallpaperFromAPI {
    try {
        Write-Host "Fetching Spotlight wallpaper from API: $apiUrl"
        Add-LogEntry -message "Fetching Spotlight wallpaper from API"
        
        # Get API response
        $response = Invoke-WebRequest -Uri $apiUrl -UseBasicParsing -TimeoutSec 30
        $json = $response.Content
        
        # Parse JSON response
        try {
            $data = $json | ConvertFrom-Json
            
            # Extract landscape URL
            $landscapeUrl = $data.landscape_url
            
            if (-not $landscapeUrl) {
                throw "Landscape URL not found in API response"
            }
            
            Write-Host "Found landscape URL: $landscapeUrl"
            
            # Generate filename with timestamp
            $timestamp = Get-Date -Format "yyyyMMdd_HHmmss"
            $imageExtension = [System.IO.Path]::GetExtension($landscapeUrl)
            if (-not $imageExtension) {
                $imageExtension = ".jpg"  # Default to jpg if no extension
            }
            
            $imageFileName = "$imageNameBase$timestamp$imageExtension"
            $imagePath = Join-Path -Path $saveFolder -ChildPath $imageFileName
            
            # Download the image
            if (Download-ImageWithRetry -url $landscapeUrl -outputPath $imagePath -maxRetries $maxRetries -retryDelay $retryDelay) {
                # Verify file size
                $fileInfo = Get-Item -Path $imagePath
                if ($fileInfo.Length -ge $minFileSize) {
                    return @{
                        Path = $imagePath
                        Size = $fileInfo.Length
                        URL = $landscapeUrl
                    }
                } else {
                    Write-Host "Image file is too small: $([math]::Round($fileInfo.Length / 1KB, 2)) KB (minimum: $([math]::Round($minFileSize / 1KB, 2)) KB)"
                    Add-LogEntry -message "Image file too small: $($fileInfo.Length) bytes"
                    Remove-Item -Path $imagePath -Force
                    return $null
                }
            }
            
            return $null
        } catch {
            Write-Host "Error parsing JSON response: $($_.Exception.Message)"
            Add-LogEntry -message "Error parsing JSON response: $($_.Exception.Message)"
            Write-Host "Raw API response: $json"
            return $null
        }
    } catch {
        Write-Host "Error fetching from API: $($_.Exception.Message)"
        Add-LogEntry -message "Error fetching from API: $($_.Exception.Message)"
        return $null
    }
}

# Main execution
try {
    # First, clean up old wallpapers
    Cleanup-OldWallpapers
    
    # Try to get Spotlight wallpaper from API
    $wallpaperInfo = Get-SpotlightWallpaperFromAPI
    
    if ($wallpaperInfo) {
        Write-Host "Selected image: $($wallpaperInfo.Path) ($([math]::Round($wallpaperInfo.Size / 1MB, 2)) MB)"
        Add-LogEntry -message "Selected Spotlight image from API: $($wallpaperInfo.Path)"
        
        # Set as wallpaper
        if (Set-Wallpaper -imagePath $wallpaperInfo.Path) {
            Write-Host "Wallpaper successfully set! Please check your desktop."
            Add-LogEntry -message "Wallpaper successfully set: $($wallpaperInfo.Path)"
        }
    } else {
        Write-Host "No suitable Spotlight images available from API at this time."
        Write-Host "Please check your internet connection or try again later."
        Add-LogEntry -message "No suitable Spotlight images available from API"
    }
    
} catch {
    Write-Host "Error in main execution: $($_.Exception.Message)"
    Add-LogEntry -message "Error in main execution: $($_.Exception.Message)"
}

Write-Host "Spotlight API Wallpaper Script completed!"
Add-LogEntry -message "Script completed"