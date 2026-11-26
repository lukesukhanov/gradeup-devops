<#macro emailLayout>
<html lang="${locale.language}" dir="${(ltr)?then('ltr','rtl')}">
<body style="margin:0;padding:0;background-color:#f0f3f5;color:#000000;font-family:Arial,Helvetica,sans-serif;">
    <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background-color:#f0f3f5;padding:24px 12px;">
        <tr>
            <td align="center">
                <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="max-width:560px;background-color:#ffffff;border:1px solid #dce4e7;border-radius:8px;">
                    <tr>
                        <td style="padding:24px 24px 8px 24px;color:#19535f;font-size:24px;font-weight:bold;">
                            GradeUp
                        </td>
                    </tr>
                    <tr>
                        <td style="padding:0 24px 24px 24px;font-size:15px;line-height:1.55;color:#000000;">
                            <#nested>
                        </td>
                    </tr>
                    <tr>
                        <td style="padding:16px 24px 24px 24px;border-top:1px solid #dce4e7;color:#61717b;font-size:12px;line-height:1.5;">
                            ${msg("emailFooter")}
                        </td>
                    </tr>
                </table>
            </td>
        </tr>
    </table>
</body>
</html>
</#macro>
