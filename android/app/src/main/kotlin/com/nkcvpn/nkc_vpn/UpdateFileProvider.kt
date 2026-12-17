package com.nkcvpn.nkc_vpn

import androidx.core.content.FileProvider

/** Hands a downloaded update to Android's package installer. Own class: no clash with plugins' providers. */
class UpdateFileProvider : FileProvider()
