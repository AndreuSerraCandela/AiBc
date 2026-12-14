codeunit 50020 "LLM Import Management"
{
    procedure ComprobarLicenciaYDesinstalarSiProcede()
    var
        Client: HttpClient;
        RequestMsg: HttpRequestMessage;
        ResponseMsg: HttpResponseMessage;
        Url: Text;
        ExtId: Text;
        Body: Text;
        EncKey: Text;
        Json: JsonObject;
        T: JsonToken;
        Blocked: Boolean;
        Perpetual: Boolean;
        EndTxt: Text;
        EndDate: Date;
        TodayDate: Date;
        ModuleInfo: ModuleInfo;


    begin
        NavApp.GetCurrentModuleInfo(ModuleInfo);
        ExtId := ModuleInfo.Id();
        Url := 'http://localhost:5000/api/v1/license-key?extension_id=' + LowerCase(ExtId);

        RequestMsg.SetRequestUri(Url);
        RequestMsg.Method('GET');
        // Si usas MYBELIC_API_TOKEN:
        // RequestMsg.GetHeaders().Add('X-MyBeLic-Token', 'tu-token-secreto');

        if not Client.Send(RequestMsg, ResponseMsg) then
            Error('No se pudo contactar con el servidor de licencias.');

        ResponseMsg.Content().ReadAs(Body);

        if ResponseMsg.HttpStatusCode() = 404 then begin
            DesinstalarMiExtension();
            exit;
        end;

        if not ResponseMsg.IsSuccessStatusCode() then
            Error(StrSubstNo('Licencias: HTTP %1 %2', ResponseMsg.HttpStatusCode(), Body));

        if not Json.ReadFrom(Body) then
            Error('Respuesta JSON no válida.');

        if not Json.Get('encrypted_key', T) then
            Error('Falta encrypted_key en la respuesta.');
        if not T.IsValue() then
            Error('encrypted_key no es un valor JSON.');
        if T.AsValue().IsNull() then
            Error('encrypted_key es null.');
        EncKey := T.AsValue().AsText();

        // Aquí debe ir el descifrado AES-256-CBC del hex EncKey con el mismo secreto
        // que MYBELIC_LICENSE_SECRET (normalmente vía dotnet interop On-Prem, o un
        // Codeunit auxiliar en C#). Sin descifrar no puedes leer p, b, e.
        //
        // Si descifraras y obtuvieras el JSON en Text (p.ej. PlainJson):
        //   Json2.ReadFrom(PlainJson);
        //   Blocked := Json2.GetInteger('b') = 1;
        //   Perpetual := Json2.GetInteger('p') = 1;
        //   EndTxt := Json2.GetText('e'); // '' o 'YYYYMMDD'
        //
        // Pseudocódigo tras tener Blocked, Perpetual, EndTxt:
        TodayDate := Today();
        if Blocked then
            DesinstalarMiExtension()
        else if not Perpetual then begin
            if EndTxt = '' then
                DesinstalarMiExtension()
            else begin
                EndDate := Text2DateYYYYMMDD(EndTxt); // implementar conversión
                if TodayDate > EndDate then
                    DesinstalarMiExtension();
            end;
        end;
    end;

    // Conversión auxiliar (idea): leer YYYYMMDD a Date.
    local procedure Text2DateYYYYMMDD(Txt: Text): Date
    var
        Y: Integer;
        M: Integer;
        D: Integer;
    begin
        if StrLen(Txt) <> 8 then
            Error('Fecha fin inválida en token.');
        Evaluate(Y, CopyStr(Txt, 1, 4));
        Evaluate(M, CopyStr(Txt, 5, 2));
        Evaluate(D, CopyStr(Txt, 7, 2));
        exit(DMY2DATE(D, M, Y));
    end;

    // Desinstalar extensión (nombre de API según versión de BC)

    // Microsoft ha expuesto distintos codeunits según plataforma y versión. Ajusta el
    //nombre real de tu instalación (búsqueda en símbolos: "Uninstall" / "Extension").

    // Patrón habitual (On-Prem / versiones con Extension Management):

    local procedure DesinstalarMiExtension()
    var
        ModuleInfo: ModuleInfo;
        ExtMgmt: Codeunit "Extension Management"; // el ID/nombre puede variar
    begin
        NavApp.GetCurrentModuleInfo(ModuleInfo);
        // Ejemplo orientativo — validar en tu BC:
        ExtMgmt.UninstallExtension(ModuleInfo.PackageId(), false);
        //
        // Si tu plataforma expone otro procedimiento (p.ej. NavApp, ExtensionMarketplace),
        // sustituye esta llamada por el API soportado en tu build.
    end;

    //    Notas:
    //    - No puedes desinstalar la extensión que está ejecutando el propio código de
    //      comprobación dentro del mismo proceso de forma trivial; lo habitual es tener
    //      una extensión "loader" pequeña que comprueba la licencia y desinstala OTRA
    //      extensión (paquete distinto), o programar la desinstalación vía tarea / sesión.
    //    - En SaaS las restricciones de dotnet y de desinstalación automática son mayores;
    //      valora comprobar licencia en servidor y bloquear uso sin desinstalar.

    // 5) Resumen criptográfico (para implementar el descifrado en C#/AL)

    //    - Entrada: cadena hex de 128 caracteres -> 64 bytes.
    //    - Bytes 0-15: IV.
    //    - Bytes 16-63: ciphertext (48 bytes).
    //    - Clave AES: SHA256( UTF8(MYBELIC_LICENSE_SECRET) ) -> 32 bytes.
    //    - Modo: CBC, PKCS7 al desencriptar.
    //    - Tras quitar PKCS7: quedan 32 bytes; eliminar bytes 0x00 finales; UTF-8 -> JSON.

    // ================================================================================



    procedure OpenImportWorksheet(var PurchHeader: Record "Purchase Header")
    var
        ImportPage: Page "Purchase Line Import";
    begin
        PurchHeader.TestField("Buy-from Vendor No.");
        ImportPage.SetPurchHeader(PurchHeader);
        ImportPage.RunModal();
    end;

    procedure PdfStreamToBase64(var PdfInStream: InStream): Text
    var
        Base64Conv: Codeunit "Base64 Convert";
        OutStr: OutStream;
    begin
        exit(Base64Conv.ToBase64(PdfInStream));
    end;

    procedure PreparePdfBase64(var PdfInStream: InStream; var CompanyInfo: Record "Company Information"; var Base64Out: Text): Boolean
    var
        TempBlob: Codeunit "Temp Blob";
        Base64Conv: Codeunit "Base64 Convert";
        OutStr: OutStream;
        CopyInStr: InStream;
        MaxBytesMb: Integer;
        CtxTokens: Integer;
        OverheadTokens: Integer;
        MaxBinaryFromContext: Integer;
        EffectiveMaxBinary: Integer;
    begin
        Clear(Base64Out);
        TempBlob.CreateOutStream(OutStr);
        CopyStream(OutStr, PdfInStream);

        MaxBytesMb := CompanyInfo."LLM Max PDF Size (MB)";
        if MaxBytesMb <= 0 then
            MaxBytesMb := 15;

        CtxTokens := CompanyInfo."LLM Context Length";
        if CtxTokens <= 0 then
            CtxTokens := 32768;

        // ~3 tokens por byte de PDF en Base64 (aprox.); reservamos margen para system prompt, instrucciones y JSON de la petición.
        OverheadTokens := 2000;
        if CtxTokens <= OverheadTokens then
            Error('El campo Contexto modelo LLM (tokens) debe ser mayor que %1.', OverheadTokens);

        MaxBinaryFromContext := (CtxTokens - OverheadTokens) * 3;

        // Límite más restrictivo entre MB configurados y lo que cabe en el contexto del modelo.
        EffectiveMaxBinary := MaxBytesMb * 1024 * 1024;
        if MaxBinaryFromContext < EffectiveMaxBinary then
            EffectiveMaxBinary := MaxBinaryFromContext;

        if TempBlob.Length() > EffectiveMaxBinary then begin
            if TempBlob.Length() > MaxBinaryFromContext then
                Error(
                  'El PDF es demasiado grande para el contexto actual (%1 tokens en Información de la empresa). ' +
                  'Con ese contexto el tamaño máx. aproximado del fichero es %2 KB. ' +
                  'Subid el deslizador de contexto al cargar el modelo en LM Studio y el mismo valor en "Contexto modelo LLM (tokens)", ' +
                  'o enviad un PDF más pequeño / solo las páginas del presupuesto.',
                  CtxTokens, MaxBinaryFromContext div 1024);
            Error('El PDF supera el tamaño máximo configurado (%1 MB).', MaxBytesMb);
        end;

        TempBlob.CreateInStream(CopyInStr);
        Base64Out := Base64Conv.ToBase64(CopyInStr);
        exit(StrLen(Base64Out) > 0);
    end;

    procedure PreparePdfBase64ForUtilesIA(var PdfInStream: InStream; var CompanyInfo: Record "Company Information"; var Base64Out: Text): Boolean
    var
        TempBlob: Codeunit "Temp Blob";
        Base64Conv: Codeunit "Base64 Convert";
        OutStr: OutStream;
        CopyInStr: InStream;
        MaxBytesMb: Integer;
        MaxBytes: Integer;
    begin
        Clear(Base64Out);
        TempBlob.CreateOutStream(OutStr);
        CopyStream(OutStr, PdfInStream);

        MaxBytesMb := CompanyInfo."LLM Max PDF Size (MB)";
        if MaxBytesMb <= 0 then
            MaxBytesMb := 15;
        MaxBytes := MaxBytesMb * 1024 * 1024;
        if TempBlob.Length() > MaxBytes then
            Error('El PDF supera el tamaño máximo configurado (%1 MB).', MaxBytesMb);

        TempBlob.CreateInStream(CopyInStr);
        Base64Out := Base64Conv.ToBase64(CopyInStr);
        exit(StrLen(Base64Out) > 0);
    end;

    procedure CallUtilesIAProcess(Base64Pdf: Text; VendorNo: Code[20]; var PurchaseHistoryLines: JsonArray; var CompanyInfo: Record "Company Information"; var AssistantText: Text): Boolean
    var
        HttpClient: HttpClient;
        HttpContent: HttpContent;
        HttpHeaders: HttpHeaders;
        HttpResponse: HttpResponseMessage;
        JsonReq: JsonObject;
        ReqBody: Text;
        FullBody: Text;
        ServiceUrl: Text;
        TimeoutMs: Integer;
        Ctx: Integer;
    begin
        Clear(AssistantText);
        CompanyInfo.TestField("UtilesIA Service URL");
        CompanyInfo.TestField("LLM Endpoint URL");
        CompanyInfo.TestField("LLM Model Name");

        JsonReq.Add('pdf_base64', Base64Pdf);
        JsonReq.Add('api_url', CompanyInfo."LLM Endpoint URL");
        JsonReq.Add('model_name', CompanyInfo."LLM Model Name");
        JsonReq.Add('vendor_no', VendorNo);
        Ctx := CompanyInfo."LLM Context Length";
        if Ctx <= 0 then
            Ctx := 32768;
        JsonReq.Add('context_length', Ctx);
        JsonReq.Add('purchase_history_lines', PurchaseHistoryLines);

        JsonReq.WriteTo(ReqBody);

        ServiceUrl := NormalizeUtilesIAServiceUrl(CompanyInfo."UtilesIA Service URL");

        HttpContent.WriteFrom(ReqBody);
        HttpContent.GetHeaders(HttpHeaders);
        HttpHeaders.Clear();
        HttpHeaders.Add('Content-Type', 'application/json');

        TimeoutMs := CompanyInfo."LLM Request Timeout (ms)";
        if TimeoutMs <= 0 then
            TimeoutMs := 120000;
        HttpClient.Timeout := TimeoutMs;

        if not HttpClient.Post(ServiceUrl, HttpContent, HttpResponse) then begin
            AssistantText := 'No se pudo conectar al servicio UtilesIA.';
            exit(false);
        end;

        HttpResponse.Content().ReadAs(FullBody);
        if not HttpResponse.IsSuccessStatusCode() then begin
            AssistantText := FullBody;
            exit(false);
        end;

        if not ParseUtilesIAResponse(FullBody, AssistantText) then begin
            AssistantText := FullBody;
            exit(false);
        end;

        if not UtilesIAResponseAssistantJsonOk(FullBody) then begin
            if UtilesIAResponseAssistantJsonPartial(FullBody) then
                AssistantText := StrSubstNo(
                  'UtilesIA: el LLM devolvió JSON incompleto (solo parte de las líneas; p. ej. comillas en descripción). No se importó. Recorte: %1',
                  CopyStr(AssistantText, 1, 400))
            else
                AssistantText := StrSubstNo(
                  'UtilesIA: el LLM no devolvió JSON válido (assistant_json_ok=false). ¿PDF escaneado sin OCR? Recorte: %1',
                  CopyStr(AssistantText, 1, 400));
            exit(false);
        end;

        exit(true);
    end;

    local procedure UtilesIAResponseAssistantJsonOk(FullBody: Text): Boolean
    var
        JsonRoot: JsonObject;
        Tok: JsonToken;
    begin
        if not JsonRoot.ReadFrom(FullBody) then
            exit(true);
        if not JsonRoot.Get('assistant_json_ok', Tok) then
            exit(true);
        if not Tok.IsValue() then
            exit(true);
        if Tok.AsValue().IsNull() then
            exit(true);
        exit(Tok.AsValue().AsBoolean());
    end;

    local procedure UtilesIAResponseAssistantJsonPartial(FullBody: Text): Boolean
    var
        JsonRoot: JsonObject;
        Tok: JsonToken;
    begin
        if not JsonRoot.ReadFrom(FullBody) then
            exit(false);
        if not JsonRoot.Get('assistant_json_partial', Tok) then
            exit(false);
        if not Tok.IsValue() then
            exit(false);
        if Tok.AsValue().IsNull() then
            exit(false);
        exit(Tok.AsValue().AsBoolean());
    end;

    procedure BuildPurchaseHistoryJsonLines(VendorNo: Code[20]; MaxLines: Integer; var Lines: JsonArray)
    var
        InvHdr: Record "Purch. Inv. Header";
        InvLine: Record "Purch. Inv. Line";
        LineTxt: Text;
        Added: Integer;
        DescSafe: Text[250];
    begin
        if not Lines.ReadFrom('[]') then;
        if (VendorNo = '') or (MaxLines <= 0) then
            exit;

        InvHdr.Reset();
        InvHdr.SetCurrentKey("Buy-from Vendor No.", "Posting Date");
        InvHdr.SetAscending("Posting Date", false);
        InvHdr.SetRange("Buy-from Vendor No.", VendorNo);
        if not InvHdr.FindSet() then
            exit;

        Added := 0;
        repeat
            InvLine.Reset();
            InvLine.SetRange("Document No.", InvHdr."No.");
            InvLine.SetFilter(Type, '<>%1', InvLine.Type::" ");
            if InvLine.FindSet() then
                repeat
                    if Added >= MaxLines then
                        exit;
                    DescSafe := InvLine.Description;
                    DescSafe := CopyStr(DescSafe, 1, MaxStrLen(DescSafe));
                    DescSafe := ConvertStr(DescSafe, '|', '/');
                    LineTxt := StrSubstNo('%1|%2|%3|%4', PurchLineTypeToken(InvLine.Type), InvLine."No.", DescSafe, InvHdr."Posting Date");
                    Lines.Add(LineTxt);
                    Added += 1;
                until InvLine.Next() = 0;
        until InvHdr.Next() = 0;
    end;

    local procedure PurchLineTypeToken(LineType: Enum "Purchase Line Type"): Text[30]
    begin
        case LineType of
            LineType::Item:
                exit('Item');
            LineType::"G/L Account":
                exit('G_L_Account');
            LineType::Resource:
                exit('Resource');
            LineType::"Fixed Asset":
                exit('Fixed_Asset');
            LineType::"Charge (Item)":
                exit('Charge_Item');
            else
                exit('Item');
        end;
    end;

    local procedure NormalizeUtilesIAServiceUrl(BaseUrl: Text): Text
    var
        U: Text;
        Len: Integer;
    begin
        U := DelChr(BaseUrl, '<>', ' ');
        if U = '' then
            exit('');
        Len := StrLen(U);
        while (Len > 0) and (CopyStr(U, Len, 1) = '/') do begin
            U := CopyStr(U, 1, Len - 1);
            Len := Len - 1;
        end;

        // Ya termina en /process-json
        if (StrLen(U) >= 13) and (CopyStr(U, StrLen(U) - 12, 13) = '/process-json') then
            exit(U);

        // Algunos usuarios ponían .../process (multipart); sustituir por /process-json (no duplicar ruta).
        if (StrLen(U) >= 8) and (CopyStr(U, StrLen(U) - 7, 8) = '/process') then
            exit(CopyStr(U, 1, StrLen(U) - 8) + '/process-json');

        exit(U + '/process-json');
    end;

    local procedure ParseUtilesIAResponse(FullBody: Text; var AssistantText: Text): Boolean
    var
        JsonRoot: JsonObject;
        Tok: JsonToken;
    begin
        Clear(AssistantText);
        if not JsonRoot.ReadFrom(FullBody) then
            exit(false);
        if not JsonRoot.Get('assistant_text', Tok) then
            exit(false);
        if not Tok.IsValue() then
            exit(false);
        AssistantText := Tok.AsValue().AsText();
        exit(StrLen(AssistantText) > 0);
    end;

    procedure GetCompanyInformationForLLM(var CompanyInfo: Record "Company Information")
    begin
        CompanyInfo.Reset();
        if not CompanyInfo.FindFirst() then
            Error('No se encontró el registro de Información de la empresa.');
    end;

    procedure CallLLMForLines(Base64Pdf: Text; var CompanyInfo: Record "Company Information"; var ResponseText: Text): Boolean
    var
        HttpClient: HttpClient;
        HttpContent: HttpContent;
        HttpHeaders: HttpHeaders;
        HttpResponse: HttpResponseMessage;
        ReqBody: Text;
        JsonReq: JsonObject;
        JsonMsgArr: JsonArray;
        JsonMsg: JsonObject;
        JsonSys: JsonObject;
        FullBody: Text;
        AssistantOnly: Text;
        TimeoutMs: Integer;
    begin
        Clear(ResponseText);
        CompanyInfo.TestField("LLM Endpoint URL");
        JsonReq.Add('model', CompanyInfo."LLM Model Name");
        JsonReq.Add('temperature', 0);
        JsonReq.Add('stream', false);

        JsonSys.Add('role', 'system');
        JsonSys.Add('content', GetSystemPrompt());

        JsonMsg.Add('role', 'user');
        JsonMsg.Add('content', StrSubstNo(GetUserPromptTemplate(), Base64Pdf));

        JsonMsgArr.Add(JsonSys);
        JsonMsgArr.Add(JsonMsg);
        JsonReq.Add('messages', JsonMsgArr);

        JsonReq.WriteTo(ReqBody);

        HttpContent.WriteFrom(ReqBody);
        HttpContent.GetHeaders(HttpHeaders);
        HttpHeaders.Clear();
        HttpHeaders.Add('Content-Type', 'application/json');

        TimeoutMs := CompanyInfo."LLM Request Timeout (ms)";
        if TimeoutMs <= 0 then
            TimeoutMs := 120000;
        HttpClient.Timeout := TimeoutMs;

        if not HttpClient.Post(CompanyInfo."LLM Endpoint URL", HttpContent, HttpResponse) then begin
            ResponseText := 'No se pudo conectar al servidor LLM.';
            exit(false);
        end;

        HttpResponse.Content().ReadAs(FullBody);
        if not HttpResponse.IsSuccessStatusCode() then begin
            ResponseText := FullBody;
            exit(false);
        end;

        if not ParseAssistantContent(FullBody, AssistantOnly) then begin
            ResponseText := FullBody;
            exit(false);
        end;

        ResponseText := AssistantOnly;
        exit(true);
    end;

    local procedure ParseAssistantContent(FullJson: Text; var OutAssistantText: Text): Boolean
    var
        JsonRoot: JsonObject;
        Tok: JsonToken;
        Choices: JsonArray;
        ChoiceObj: JsonObject;
        MsgObj: JsonObject;
    begin
        OutAssistantText := '';
        if not JsonRoot.ReadFrom(FullJson) then
            exit(false);
        if not JsonRoot.Get('choices', Tok) then
            exit(false);
        Choices := Tok.AsArray();
        if Choices.Count() = 0 then
            exit(false);
        if not Choices.Get(0, Tok) then
            exit(false);
        ChoiceObj := Tok.AsObject();
        if not ChoiceObj.Get('message', Tok) then
            exit(false);
        MsgObj := Tok.AsObject();
        if not MsgObj.Get('content', Tok) then
            exit(false);
        OutAssistantText := Tok.AsValue().AsText();
        exit(true);
    end;

    procedure ParseLinesFromAssistantJson(AssistantText: Text; var Buf: Record "Purchase Line" temporary; DocumentoNo: Code[20]): Boolean
    var
        Clean: Text;
        Arr: JsonArray;
        Tok: JsonToken;
        Obj: JsonObject;
        LineNo: Integer;
        Desc: Text;
        Qty: Decimal;
        Cost: Decimal;
        DtoPct: Decimal;
        LineAmount: Decimal;
        GrossUnitCost: Decimal;
        NetUnitCost: Decimal;
        VItem: Text;
    begin
        Buf.Reset();
        Buf.DeleteAll();
        Clean := StripMarkdownCodeFence(AssistantText);
        if not Arr.ReadFrom(Clean) then
            exit(false);

        LineNo := 0;
        foreach Tok in Arr do begin
            Obj := Tok.AsObject();
            LineNo += 10000;
            Buf.Init();
            Buf."Line No." := LineNo;
            Buf."Document No." := DocumentoNo;
            Buf."Document Type" := Buf."Document Type"::Order;
            Desc := GetJsonText(Obj, 'description');
            if Desc = '' then
                Desc := GetJsonText(Obj, 'descripcion');
            Buf.Description := CopyStr(Desc, 1, MaxStrLen(Buf.Description));
            Qty := GetJsonQuantity(Obj, 'cantidad');
            if Qty = 0 then
                Qty := GetJsonQuantity(Obj, 'quantity');
            Cost := GetJsonDecimal(Obj, 'directUnitCost');
            if Cost = 0 then
                Cost := GetJsonDecimal(Obj, 'precioNeto');
            if Cost = 0 then
                Cost := GetJsonDecimal(Obj, 'netUnitCost');
            if Cost = 0 then
                Cost := GetJsonDecimal(Obj, 'precioUnitario');
            if Cost = 0 then
                Cost := GetJsonDecimal(Obj, 'unitPrice');

            DtoPct := GetJsonDecimal(Obj, 'lineDiscountPct');
            if DtoPct = 0 then
                DtoPct := GetJsonDecimal(Obj, 'line_discount_pct');
            if DtoPct = 0 then
                DtoPct := GetJsonDecimal(Obj, 'dto');
            if DtoPct = 0 then
                DtoPct := GetJsonDecimal(Obj, 'documentDiscountPct');
            If DtoPct < 0 Then DtoPct := DtoPct * -1;

            LineAmount := GetJsonDecimal(Obj, 'lineAmount');
            if LineAmount = 0 then
                LineAmount := GetJsonDecimal(Obj, 'importe');
            if LineAmount = 0 then
                LineAmount := GetJsonDecimal(Obj, 'importeLinea');
            if LineAmount = 0 then
                LineAmount := GetJsonDecimal(Obj, 'amount');
            if LineAmount = 0 then
                LineAmount := GetJsonDecimal(Obj, 'lineTotal');

            GrossUnitCost := GetJsonDecimal(Obj, 'grossUnitCost');
            if GrossUnitCost = 0 then
                GrossUnitCost := GetJsonDecimal(Obj, 'listUnitPrice');
            if GrossUnitCost = 0 then
                GrossUnitCost := GetJsonDecimal(Obj, 'grossUnitPrice');
            if GrossUnitCost = 0 then
                GrossUnitCost := GetJsonDecimal(Obj, 'precio');
            if GrossUnitCost = 0 then
                GrossUnitCost := GetJsonDecimal(Obj, 'precioUnitario');
            if GrossUnitCost = 0 then
                GrossUnitCost := GetJsonDecimal(Obj, 'unitPrice');

            NetUnitCost := GetJsonDecimal(Obj, 'netUnitCost');
            if NetUnitCost = 0 then
                NetUnitCost := GetJsonDecimal(Obj, 'netUnitPrice');
            if NetUnitCost = 0 then
                NetUnitCost := GetJsonDecimal(Obj, 'precioNeto');
            if NetUnitCost = 0 then
                NetUnitCost := GetJsonDecimal(Obj, 'neto');

            CorrectQuantityFromLineAmount(Qty, Cost, DtoPct, LineAmount, GrossUnitCost, NetUnitCost);
            Buf.Quantity := Qty;
            Buf."Direct Unit Cost" := Cost;
            Buf."Line discount %" := DtoPct;

            VItem := GetJsonText(Obj, 'vendorItemNo');
            if VItem = '' then
                VItem := GetJsonText(Obj, 'codigoProveedor');
            Buf."Vendor Item No." := CopyStr(VItem, 1, MaxStrLen(Buf."Vendor Item No."));
            ApplyLineTypeAndNoFromJson(Obj, Buf);
            if PurchaseImportLineAlreadyInBuffer(Buf) then
                continue;
            buf.Finished := true;
            Buf.Insert();
        end;
        exit(Buf.FindFirst());
    end;

    local procedure GetJsonText(var Obj: JsonObject; KeyName: Text): Text
    var
        Tok: JsonToken;
        Jv: JsonValue;
    begin
        if not Obj.Get(KeyName, Tok) then
            exit('');
        if not Tok.IsValue() then
            exit('');
        Jv := Tok.AsValue();
        if Jv.IsNull() then
            exit('');
        exit(Jv.AsText());
    end;

    local procedure ApplyLineTypeAndNoFromJson(var Obj: JsonObject; var Buf: Record "Purchase Line")
    var
        Lt: Text;
        NoTxt: Text;
    begin
        Lt := GetJsonText(Obj, 'lineType');
        if Lt = '' then
            Lt := GetJsonText(Obj, 'line_type');
        if Lt <> '' then
            TryMapJsonLineType(Lt, Buf.Type);

        NoTxt := GetJsonText(Obj, 'no');
        if NoTxt = '' then
            NoTxt := GetJsonText(Obj, 'No');
        if NoTxt <> '' then
            Buf."No." := CopyStr(NoTxt, 1, MaxStrLen(Buf."No."));
    end;

    local procedure TryMapJsonLineType(Token: Text; var LineType: Enum "Purchase Line Type"): Boolean
    var
        T: Text;
    begin
        T := DelChr(Token, '<>', ' ');
        if T = '' then
            exit(false);
        T := UpperCase(T);
        T := ConvertStr(T, '/', '_');
        T := ConvertStr(T, '\', '_');
        T := ConvertStr(T, ' ', '_');
        case T of
            'ITEM':
                begin
                    LineType := LineType::Item;
                    exit(true);
                end;
            'G_L_ACCOUNT', 'GLACCOUNT', 'GL_ACCOUNT', 'CUENTA':
                begin
                    LineType := LineType::"G/L Account";
                    exit(true);
                end;
            'RESOURCE':
                begin
                    LineType := LineType::Resource;
                    exit(true);
                end;
            'FIXED_ASSET':
                begin
                    LineType := LineType::"Fixed Asset";
                    exit(true);
                end;
            'CHARGE_ITEM', 'CHARGE':
                begin
                    LineType := LineType::"Charge (Item)";
                    exit(true);
                end;
            else
                exit(false);
        end;
    end;

    local procedure GetJsonDecimal(var Obj: JsonObject; KeyName: Text): Decimal
    var
        Tok: JsonToken;
        Jv: JsonValue;
        DecVal: Decimal;
        T: Text;
    begin
        if not Obj.Get(KeyName, Tok) then
            exit(0);
        if not Tok.IsValue() then
            exit(0);
        Jv := Tok.AsValue();
        if Jv.IsNull() then
            exit(0);
        T := DelChr(Jv.AsText(), '=', ' ');
        if T = '' then
            exit(0);
        T := NormalizeJsonDecimalForEvaluate(T);
        if Evaluate(DecVal, T) then
            exit(DecVal);
        exit(0);
    end;

    local procedure GetJsonQuantity(var Obj: JsonObject; KeyName: Text): Decimal
    var
        Tok: JsonToken;
        Jv: JsonValue;
        DecVal: Decimal;
        T: Text;
    begin
        if not Obj.Get(KeyName, Tok) then
            exit(0);
        if not Tok.IsValue() then
            exit(0);
        Jv := Tok.AsValue();
        if Jv.IsNull() then
            exit(0);
        T := DelChr(Jv.AsText(), '=', ' ');
        if T = '' then
            exit(0);
        T := NormalizeJsonQuantityForEvaluate(T);
        if Evaluate(DecVal, T) then
            exit(DecVal);
        exit(0);
    end;

    local procedure NormalizeJsonDecimalForEvaluate(T: Text): Text
    var
        DotPos: Integer;
        CommaPos: Integer;
        AfterFirstDot: Text;
    begin
        CommaPos := StrPos(T, ',');
        DotPos := StrPos(T, '.');
        if CommaPos > 0 then
            exit(T);
        if DotPos = 0 then
            exit(T);
        AfterFirstDot := CopyStr(T, DotPos + 1);
        if StrPos(AfterFirstDot, '.') > 0 then
            exit(T);
        exit(ConvertStr(T, '.', ','));
    end;

    local procedure NormalizeJsonQuantityForEvaluate(T: Text): Text
    var
        DotPos: Integer;
        CommaPos: Integer;
        AfterFirstDot: Text;
    begin
        CommaPos := StrPos(T, ',');
        DotPos := StrPos(T, '.');
        if CommaPos > 0 then
            exit(T);
        if DotPos = 0 then
            exit(T);

        AfterFirstDot := CopyStr(T, DotPos + 1);
        if (StrPos(AfterFirstDot, '.') = 0) and (StrLen(AfterFirstDot) = 3) then
            exit(DelChr(T, '=', '.'));

        exit(ConvertStr(T, '.', ','));
    end;

    local procedure CorrectQuantityFromLineAmount(var Qty: Decimal; var Cost: Decimal; var DtoPct: Decimal; LineAmount: Decimal; GrossUnitCost: Decimal; NetUnitCost: Decimal)
    var
        Factor: Decimal;
        Denominator: Decimal;
        CandidateQty: Decimal;
        CandidateCost: Decimal;
        InferredDiscountPct: Decimal;
    begin
        if LineAmount = 0 then
            exit;

        if RelativeDifference(Cost, LineAmount) <= 0.001 then
            Cost := 0;

        // Caso típico del modelo visual: quantity contiene el precio bruto (0,2975)
        // y netUnitPrice pierde el cero inicial (1,785 en vez de 0,1785).
        if (Qty > 0) and (Qty < 1) and (NetUnitCost > 1) then begin
            CandidateCost := NetUnitCost / 10;
            if RelativeDifference(CandidateCost, Qty * 0.6) <= 0.02 then begin
                CandidateQty := SafeDivide(LineAmount, CandidateCost);
                if CandidateQty > 0 then begin
                    Qty := NormalizeQuantityCandidate(CandidateQty);
                    Cost := CandidateCost;
                    DtoPct := 0;
                    exit;
                end;
            end;
        end;

        // Caso "2.000,00" leído como 2. Si con el precio unitario el descuento
        // implícito es razonable, usamos miles y dejamos coste neto.
        if IsSmallInteger(Qty) and (Qty < 10) then begin
            CandidateCost := FirstNonZeroDecimal(GrossUnitCost, NetUnitCost, Cost);
            if CandidateCost <> 0 then begin
                CandidateQty := Qty * 1000;
                InferredDiscountPct := 100 * (1 - SafeDivide(LineAmount, CandidateQty * CandidateCost));
                if (InferredDiscountPct >= 0) and (InferredDiscountPct <= 80) then begin
                    Qty := CandidateQty;
                    Cost := SafeDivide(LineAmount, Qty);
                    DtoPct := 0;
                    exit;
                end;
            end;
        end;

        if (Qty > 0) and (Qty < 1) then begin
            CandidateQty := SafeDivide(LineAmount, Qty * 0.6);
            if IsNiceLargeQuantity(CandidateQty) then begin
                Qty := NormalizeQuantityCandidate(CandidateQty);
                Cost := SafeDivide(LineAmount, Qty);
                DtoPct := 0;
                exit;
            end;
        end;

        if LineAmountMatches(Qty, Cost, DtoPct, LineAmount) then
            exit;

        Factor := 1 - (DtoPct / 100);
        if Factor <= 0 then
            Factor := 1;

        Denominator := GrossUnitCost * Factor;
        if Denominator <> 0 then
            if TryApplyQuantityCandidate(Qty, LineAmount / Denominator) then
                exit;

        if NetUnitCost <> 0 then
            if TryApplyQuantityCandidate(Qty, LineAmount / NetUnitCost) then
                exit;

        Denominator := Cost * Factor;
        if Denominator <> 0 then
            if TryApplyQuantityCandidate(Qty, LineAmount / Denominator) then
                exit;

        if Cost <> 0 then
            TryApplyQuantityCandidate(Qty, LineAmount / Cost);

        if (Qty <> 0) and (Cost = 0) then
            Cost := SafeDivide(LineAmount, Qty);
    end;

    local procedure LineAmountMatches(Qty: Decimal; Cost: Decimal; DtoPct: Decimal; LineAmount: Decimal): Boolean
    var
        Factor: Decimal;
    begin
        if (Qty = 0) or (Cost = 0) or (LineAmount = 0) then
            exit(false);

        Factor := 1 - (DtoPct / 100);
        if Factor <= 0 then
            Factor := 1;

        exit((RelativeDifference(Qty * Cost * Factor, LineAmount) <= 0.02) or
             (RelativeDifference(Qty * Cost, LineAmount) <= 0.02));
    end;

    local procedure TryApplyQuantityCandidate(var Qty: Decimal; CandidateQty: Decimal): Boolean
    begin
        if CandidateQty <= 0 then
            exit(false);

        if (Qty = 0) or ((CandidateQty >= 10) and (Qty < 10)) or (CandidateQty > (Qty * 20)) then begin
            Qty := NormalizeQuantityCandidate(CandidateQty);
            exit(true);
        end;

        exit(false);
    end;

    local procedure FirstNonZeroDecimal(Value1: Decimal; Value2: Decimal; Value3: Decimal): Decimal
    begin
        if Value1 <> 0 then
            exit(Value1);
        if Value2 <> 0 then
            exit(Value2);
        exit(Value3);
    end;

    local procedure SafeDivide(Numerator: Decimal; Denominator: Decimal): Decimal
    begin
        if Denominator = 0 then
            exit(0);
        exit(Numerator / Denominator);
    end;

    local procedure IsSmallInteger(Value: Decimal): Boolean
    begin
        if Value <= 0 then
            exit(false);
        exit(Abs(Value - Round(Value, 1)) <= 0.0001);
    end;

    local procedure IsNiceLargeQuantity(Value: Decimal): Boolean
    var
        RoundedTo10: Decimal;
    begin
        if Value < 100 then
            exit(false);

        RoundedTo10 := Round(Value, 10);
        exit(RelativeDifference(RoundedTo10, Value) <= 0.005);
    end;

    local procedure NormalizeQuantityCandidate(CandidateQty: Decimal): Decimal
    var
        RoundedTo10: Decimal;
    begin
        if CandidateQty >= 100 then begin
            RoundedTo10 := Round(CandidateQty, 10);
            if RelativeDifference(RoundedTo10, CandidateQty) <= 0.005 then
                exit(RoundedTo10);
        end;

        exit(CandidateQty);
    end;

    local procedure RelativeDifference(Value: Decimal; ExpectedValue: Decimal): Decimal
    begin
        if ExpectedValue = 0 then
            exit(0);
        exit(Abs(Value - ExpectedValue) / Abs(ExpectedValue));
    end;

    local procedure StripMarkdownCodeFence(S: Text): Text
    var
        T: Text;
        P: Integer;
        P2: Integer;
    begin
        T := DelChr(S, '<>', ' ');
        if StrLen(T) > 3 then
            if CopyStr(T, 1, 3) = '```' then begin
                T := CopyStr(T, 4);
                P := StrPos(T, '[');
                if P = 0 then
                    P := StrPos(T, '{');
                if P > 0 then
                    T := CopyStr(T, P);
                P2 := StrPos(T, '```');
                if P2 > 0 then
                    T := CopyStr(T, 1, P2 - 1);
            end;
        exit(DelChr(T, '<>', ' '));
    end;

    local procedure GetSystemPrompt(): Text
    begin
        exit(
          'Eres un extractor de datos de presupuestos PDF (obras, suministros, servicios). ' +
          'Debes responder ÚNICAMENTE con un array JSON válido, sin texto antes ni después. ' +
          'Formato de cada elemento: ' +
          '{"description":"texto","quantity":0,"directUnitCost":0,"lineDiscountPct":0,"vendorItemNo":"","lineAmount":0,"grossUnitCost":0,"netUnitCost":0}. ' +
          'Si la tabla tiene columnas Cantidad, Precio, Dto, Neto e Importe: quantity es SIEMPRE Cantidad; grossUnitCost/Precio es Precio; lineDiscountPct/Dto es Dto; netUnitCost/Neto es Neto; lineAmount/Importe es Importe. ' +
          'No confundas Cantidad con Precio: por ejemplo "1.000,00 0,2975 40% 0,1785 178,50" significa quantity=1000, grossUnitCost=0.2975, lineDiscountPct=40, netUnitCost=0.1785, lineAmount=178.50. ' +
          'Usa punto decimal estándar y no uses separador de miles: 1.000,00 debe devolverse como 1000.');
    end;

    local procedure GetUserPromptTemplate(): Text
    begin
        exit(
          'El siguiente contenido es un PDF de presupuesto codificado en Base64. ' +
          'Interpreta tablas de líneas, importes y descripciones. ' +
          'Devuelve SOLO el array JSON de líneas de compra relevantes (excluye totales genéricos como subtotal IVA si no son líneas). ' +
          'Base64 del PDF:\n%1');
    end;

    procedure ApplyDefaultsFromLastVendorOrder(VendorNo: Code[20]; var Buf: Record "Purchase Line" temporary; DocumentoNo: Code[20])
    var
        Types: array[200] of Enum "Purchase Line Type";
        Nos: array[200] of Code[20];
        Cnt: Integer;
        Idx: Integer;
        LineCounter: Integer;
        Item: Record Item;
        GlAccount: Record "G/L Account";
        Resource: Record Resource;
        FixedAsset: Record "Fixed Asset";
        PurchaseLine: Record "Purchase Line";
        Charge: Record "Item Charge";
    begin
        if VendorNo = '' then
            exit;
        if not Buf.FindSet() then
            exit;

        // 1) Última factura de compra registrada (cuentas/productos ya imputados). 2) Si no hay, último pedido abierto del proveedor.
        if not TryFillTemplatesFromLastPostedPurchInvoice(VendorNo, Types, Nos, Cnt) then
            if not TryFillTemplatesFromLastPurchaseOrder(VendorNo, Types, Nos, Cnt) then
                exit;

        LineCounter := 0;
        repeat
            if (Buf.Type = Buf.Type::" ") or (Buf."No." = '') then begin
                LineCounter += 1;
                Idx := ((LineCounter - 1) mod Cnt) + 1;
                Buf.Type := Types[Idx];
                Buf."No." := Nos[Idx];
                case Buf.Type of
                    Buf.Type::"G/L Account":
                        begin
                            If Not GlAccount.Get(Buf."No.") then begin
                                Buf.Type := Buf.Type::"G/L Account";
                                PurchaseLine.SetRange("Buy-from Vendor No.", VendorNo);
                                PurchaseLine.SetRange("Type", PurchaseLine."Type"::"G/L Account");
                                If PurchaseLine.FindLast() Then Buf."No." := PurchaseLine."No.";
                            end;
                        end;
                    Buf.Type::Resource:
                        begin
                            If Not Resource.Get(Buf."No.") then begin
                                Buf.Type := Buf.Type::"G/L Account";
                                PurchaseLine.SetRange("Buy-from Vendor No.", VendorNo);
                                PurchaseLine.SetRange("Type", PurchaseLine."Type"::"G/L Account");
                                If PurchaseLine.FindLast() Then Buf."No." := PurchaseLine."No.";
                            end;
                        end;
                    Buf.Type::"Fixed Asset":
                        begin
                            If Not FixedAsset.Get(Buf."No.") then begin
                                Buf.Type := Buf.Type::"G/L Account";
                                PurchaseLine.SetRange("Buy-from Vendor No.", VendorNo);
                                PurchaseLine.SetRange("Type", PurchaseLine."Type"::"G/L Account");
                                If PurchaseLine.FindLast() Then Buf."No." := PurchaseLine."No.";
                            end;
                        end;
                    Buf.Type::"Charge (Item)":
                        begin
                            If Not Charge.Get(Buf."No.") then begin
                                Buf.Type := Buf.Type::"G/L Account";
                                PurchaseLine.SetRange("Buy-from Vendor No.", VendorNo);
                                PurchaseLine.SetRange("Type", PurchaseLine."Type"::"G/L Account");
                                If PurchaseLine.FindLast() Then Buf."No." := PurchaseLine."No.";
                            end;
                        end;
                    Buf.Type::Item:
                        begin
                            If Not Item.Get(Buf."No.") then begin
                                Buf.Type := Buf.Type::"G/L Account";
                                PurchaseLine.SetRange("Buy-from Vendor No.", VendorNo);
                                PurchaseLine.SetRange("Type", PurchaseLine."Type"::"G/L Account");
                                If PurchaseLine.FindLast() Then Buf."No." := PurchaseLine."No.";
                            end;
                        end;

                end;
                Buf.Modify();
            end;
        until Buf.Next() = 0;
    end;

    local procedure TryFillTemplatesFromLastPurchaseOrder(VendorNo: Code[20]; var Types: array[200] of Enum "Purchase Line Type"; var Nos: array[200] of Code[20]; var Cnt: Integer): Boolean
    var
        PurchHdr: Record "Purchase Header";
        PurchLine: Record "Purchase Line";
    begin
        Cnt := 0;
        if not FindLastVendorPurchaseHeader(VendorNo, PurchHdr) then
            exit(false);

        PurchLine.SetCurrentKey("Document Type", "Document No.", "Line No.");
        PurchLine.SetRange("Document Type", PurchLine."Document Type"::Order);
        PurchLine.SetRange("Document No.", PurchHdr."No.");
        PurchLine.SetFilter(Type, '<>%1', PurchLine.Type::" ");
        if PurchLine.FindSet() then
            repeat
                AppendTemplateLine(PurchLine.Type, PurchLine."No.", Types, Nos, Cnt);
            until PurchLine.Next() = 0;

        exit(Cnt > 0);
    end;

    local procedure TryFillTemplatesFromLastPostedPurchInvoice(VendorNo: Code[20]; var Types: array[200] of Enum "Purchase Line Type"; var Nos: array[200] of Code[20]; var Cnt: Integer): Boolean
    var
        InvHdr: Record "Purch. Inv. Header";
        InvLine: Record "Purch. Inv. Line";
        BestDate: Date;
        BestNo: Code[20];
    begin
        Cnt := 0;
        BestDate := 0D;
        BestNo := '';
        InvHdr.SetRange("Buy-from Vendor No.", VendorNo);
        if InvHdr.FindSet() then
            repeat
                if InvHdr."Posting Date" > BestDate then begin
                    BestDate := InvHdr."Posting Date";
                    BestNo := InvHdr."No.";
                end else
                    if (InvHdr."Posting Date" = BestDate) and (InvHdr."No." > BestNo) then
                        BestNo := InvHdr."No.";
            until InvHdr.Next() = 0;

        if BestNo = '' then
            exit(false);

        InvLine.SetCurrentKey("Document No.", "Line No.");
        InvLine.SetRange("Document No.", BestNo);
        InvLine.SetFilter(Type, '<>%1', InvLine.Type::" ");
        if InvLine.FindSet() then
            repeat
                AppendTemplateLine(InvLine.Type, InvLine."No.", Types, Nos, Cnt);
            until InvLine.Next() = 0;

        exit(Cnt > 0);
    end;

    local procedure AppendTemplateLine(LineType: Enum "Purchase Line Type"; LineNo: Code[20]; var Types: array[200] of Enum "Purchase Line Type"; var Nos: array[200] of Code[20]; var Cnt: Integer)
    begin
        if Cnt >= 200 then
            exit;
        if LineNo = '' then
            exit;
        Cnt := Cnt + 1;
        Types[Cnt] := LineType;
        Nos[Cnt] := LineNo;
    end;

    local procedure PurchaseImportLineAlreadyInBuffer(var Buf: Record "Purchase Line" temporary): Boolean
    var
        Existing: Record "Purchase Line" temporary;
    begin
        Existing.Copy(Buf, true);
        if not Existing.FindSet() then
            exit(false);
        repeat
            if ImportLinesMatch(Existing, Buf) then
                exit(true);
        until Existing.Next() = 0;
        exit(false);
    end;

    local procedure PurchaseImportLineAlreadyOnOrder(var PurchHeader: Record "Purchase Header"; var Buf: Record "Purchase Line" temporary): Boolean
    var
        PurchLine: Record "Purchase Line";
    begin
        PurchLine.SetRange("Document Type", PurchHeader."Document Type");
        PurchLine.SetRange("Document No.", PurchHeader."No.");
        PurchLine.SetRange(Type, Buf.Type);
        PurchLine.SetRange(Description, Buf.Description);
        PurchLine.SetRange(Quantity, Buf.Quantity);
        PurchLine.SetRange("Direct Unit Cost", Buf."Direct Unit Cost");
        exit(not PurchLine.IsEmpty());
    end;

    local procedure ImportLinesMatch(var Left: Record "Purchase Line"; var Right: Record "Purchase Line"): Boolean
    begin
        exit(
          (Left.Description = Right.Description) and
          (Left.Quantity = Right.Quantity) and
          (Left."Direct Unit Cost" = Right."Direct Unit Cost") and
          (Left."Vendor Item No." = Right."Vendor Item No."));
    end;

    procedure TransferBufferToPurchaseLines(var PurchHeader: Record "Purchase Header"; var Buf: Record "Purchase Line" temporary)
    var
        PurchLine: Record "Purchase Line";
        LineNo: Integer;
    begin
        PurchHeader.TestField("Buy-from Vendor No.");
        if not Buf.FindSet() then
            exit;

        LineNo := GetLastPurchLineNo(PurchHeader);
        repeat
            if PurchaseImportLineAlreadyOnOrder(PurchHeader, Buf) then
                continue;
            LineNo += 10000;
            PurchLine.Init();
            PurchLine.Validate("Document Type", PurchHeader."Document Type");
            PurchLine.Validate("Document No.", PurchHeader."No.");
            PurchLine."Line No." := LineNo;
            PurchLine.Validate(Type, Buf.Type);
            PurchLine.Validate("No.", Buf."No.");
            if Buf.Description <> '' then
                PurchLine.Validate(Description, Buf.Description);
            PurchLine.Validate(Quantity, Buf.Quantity);
            PurchLine.Validate("Direct Unit Cost", Buf."Direct Unit Cost");
            if Buf."Vendor Item No." <> '' then
                PurchLine.Validate("Vendor Item No.", Buf."Vendor Item No.");
            PurchLine.Validate("Line discount %", Buf."Line discount %");
            PurchLine.Validate("Receipt No.", Buf."Receipt No.");
            PurchLine.Validate("Receipt Line No.", Buf."Receipt Line No.");
            PurchLine.Insert(true);
        until Buf.Next() = 0;
    end;

    local procedure FindLastVendorPurchaseHeader(VendorNo: Code[20]; var PurchHdr: Record "Purchase Header"): Boolean
    var
        Ph: Record "Purchase Header";
        BestDate: Date;
        BestNo: Code[20];
    begin
        BestDate := 0D;
        BestNo := '';
        Ph.SetRange("Document Type", Ph."Document Type"::Order);
        Ph.SetRange("Buy-from Vendor No.", VendorNo);
        if Ph.FindSet() then
            repeat
                if Ph."Order Date" > BestDate then begin
                    BestDate := Ph."Order Date";
                    BestNo := Ph."No.";
                end else
                    if (Ph."Order Date" = BestDate) and (Ph."No." > BestNo) then
                        BestNo := Ph."No.";
            until Ph.Next() = 0;
        if BestNo = '' then
            exit(false);
        exit(PurchHdr.Get(PurchHdr."Document Type"::Order, BestNo));
    end;

    local procedure GetLastPurchLineNo(var PurchHeader: Record "Purchase Header"): Integer
    var
        PurchLine: Record "Purchase Line";
    begin
        PurchLine.SetRange("Document Type", PurchHeader."Document Type");
        PurchLine.SetRange("Document No.", PurchHeader."No.");
        if PurchLine.FindLast() then
            exit(PurchLine."Line No.");
        exit(0);
    end;

    [EventSubscriber(ObjectType::Table, Database::"Purchase Line", 'OnBeforeValidateNo', '', true, true)]
    local procedure OnBeforeValidateNo(var PurchaseLine: Record "Purchase Line"; xPurchaseLine: Record "Purchase Line"; CurrentFieldNo: Integer; var IsHandled: Boolean)
    begin
        if (PurchaseLine.Finished) and (PurchaseLine.IsTemporary) then
            IsHandled := true;
    end;

    [EventSubscriber(ObjectType::Table, Database::"Purchase Line", 'OnBeforeValidateType', '', true, true)]
    local procedure OnBeforeValidateType(var PurchaseLine: Record "Purchase Line"; xPurchaseLine: Record "Purchase Line"; CurrentFieldNo: Integer; var IsHandled: Boolean)
    begin
        if (PurchaseLine.Finished) and (PurchaseLine.IsTemporary) then
            IsHandled := true;
    end;

    procedure SyncVendorPurchaseHistory(VendorNo: Code[20]): Integer
    var
        CompanyInfo: Record "Company Information";
        PurchInvHeader: Record "Purch. Inv. Header";
        PurchInvLine: Record "Purch. Inv. Line";
        Synced: Integer;
        MaxLines: Integer;
    begin
        if VendorNo = '' then
            exit(0);

        if CompanyInfo.FindFirst() then
            MaxLines := CompanyInfo."LLM Purch. History Max Lines";
        if MaxLines <= 0 then
            MaxLines := 500;

        PurchInvHeader.SetCurrentKey("Buy-from Vendor No.", "Posting Date");
        PurchInvHeader.SetAscending("Posting Date", false);
        PurchInvHeader.SetRange("Buy-from Vendor No.", VendorNo);
        if not PurchInvHeader.FindSet() then
            exit(0);

        repeat
            PurchInvLine.SetRange("Document No.", PurchInvHeader."No.");
            PurchInvLine.SetFilter(Type, '<>%1', PurchInvLine.Type::" ");
            if PurchInvLine.FindSet() then
                repeat
                    if Synced >= MaxLines then
                        exit(Synced);
                    if IsRelevantPurchInvLine(PurchInvLine) then
                        if TryPostPurchInvLine(PurchInvLine) then
                            Synced += 1;
                until PurchInvLine.Next() = 0;
        until PurchInvHeader.Next() = 0;

        exit(Synced);
    end;

    [EventSubscriber(ObjectType::Table, Database::"Purch. Inv. Line", 'OnAfterInsertEvent', '', false, false)]
    local procedure PurchInvLineOnAfterInsert(var Rec: Record "Purch. Inv. Line"; RunTrigger: Boolean)
    begin
        if not IsRelevantPurchInvLine(Rec) then
            exit;

        if not TryPostPurchInvLine(Rec) then;
    end;

    [EventSubscriber(ObjectType::Table, Database::"Purch. Rcpt. Line", 'OnAfterInsertEvent', '', false, false)]
    local procedure PurchRcptLineOnAfterInsert(var Rec: Record "Purch. Rcpt. Line"; RunTrigger: Boolean)
    begin
        if not IsRelevantPurchRcptLine(Rec) then
            exit;

        if not TryPostPurchRcptLine(Rec) then;
    end;

    local procedure IsRelevantPurchInvLine(var PurchInvLine: Record "Purch. Inv. Line"): Boolean
    begin
        if PurchInvLine.Type = PurchInvLine.Type::" " then
            exit(false);
        if PurchInvLine."No." = '' then
            exit(false);
        if PurchInvLine.Description = '' then
            exit(false);
        exit(true);
    end;

    local procedure IsRelevantPurchRcptLine(var PurchRcptLine: Record "Purch. Rcpt. Line"): Boolean
    begin
        if PurchRcptLine.Type = PurchRcptLine.Type::" " then
            exit(false);
        if PurchRcptLine."No." = '' then
            exit(false);
        if PurchRcptLine.Description = '' then
            exit(false);
        exit(true);
    end;

    [TryFunction]
    local procedure TryPostPurchRcptLine(var PurchInvLine: Record "Purch. Rcpt. Line")
    var
        CompanyInfo: Record "Company Information";
        PurchInvHeader: Record "Purch. Rcpt. Header";
        HttpClient: HttpClient;
        HttpContent: HttpContent;
        HttpHeaders: HttpHeaders;
        HttpResponse: HttpResponseMessage;
        JsonReq: JsonObject;
        ReqBody: Text;
        RespBody: Text;
        ServiceUrl: Text;
        VendorNo: Code[20];
        PostingDateTxt: Text;
    begin
        if not CompanyInfo.FindFirst() then
            exit;
        if CompanyInfo."UtilesIA Service URL" = '' then
            exit;

        if PurchInvHeader.Get(PurchInvLine."Document No.") then begin
            VendorNo := PurchInvHeader."Buy-from Vendor No.";
            PostingDateTxt := Format(PurchInvHeader."Posting Date", 0, 9);
        end else
            VendorNo := PurchInvLine."Buy-from Vendor No.";

        if VendorNo = '' then
            exit;

        JsonReq.Add('vendor_no', VendorNo);
        JsonReq.Add('line_type', PurchLineTypeToken(PurchInvLine.Type));
        JsonReq.Add('no', PurchInvLine."No.");
        JsonReq.Add('description', PurchInvLine.Description);
        JsonReq.Add('vendor_item_no', PurchInvLine."Vendor Item No.");
        JsonReq.Add('source_document_type', 'Purch. Inv. Line');
        JsonReq.Add('source_document_no', PurchInvLine."Document No.");
        JsonReq.Add('source_line_no', PurchInvLine."Line No.");
        JsonReq.Add('posting_date', PostingDateTxt);
        JsonReq.WriteTo(ReqBody);

        HttpContent.WriteFrom(ReqBody);
        HttpContent.GetHeaders(HttpHeaders);
        HttpHeaders.Clear();
        HttpHeaders.Add('Content-Type', 'application/json');

        ServiceUrl := NormalizeUtilesIAHistoryUrl(CompanyInfo."UtilesIA Service URL");
        HttpClient.Timeout := 5000;
        if not HttpClient.Post(ServiceUrl, HttpContent, HttpResponse) then
            Error('No se pudo conectar con UtilesIA.');
        if not HttpResponse.IsSuccessStatusCode() then begin
            HttpResponse.Content().ReadAs(RespBody);
            Error('UtilesIA devolvió error al sincronizar histórico: %1', CopyStr(RespBody, 1, 500));
        end;
    end;

    [TryFunction]
    local procedure TryPostPurchInvLine(var PurchInvLine: Record "Purch. Inv. Line")
    var
        CompanyInfo: Record "Company Information";
        PurchInvHeader: Record "Purch. Inv. Header";
        HttpClient: HttpClient;
        HttpContent: HttpContent;
        HttpHeaders: HttpHeaders;
        HttpResponse: HttpResponseMessage;
        JsonReq: JsonObject;
        ReqBody: Text;
        RespBody: Text;
        ServiceUrl: Text;
        VendorNo: Code[20];
        PostingDateTxt: Text;
    begin
        if not CompanyInfo.FindFirst() then
            exit;
        if CompanyInfo."UtilesIA Service URL" = '' then
            exit;

        if PurchInvHeader.Get(PurchInvLine."Document No.") then begin
            VendorNo := PurchInvHeader."Buy-from Vendor No.";
            PostingDateTxt := Format(PurchInvHeader."Posting Date", 0, 9);
        end else
            VendorNo := PurchInvLine."Buy-from Vendor No.";

        if VendorNo = '' then
            exit;

        JsonReq.Add('vendor_no', VendorNo);
        JsonReq.Add('line_type', PurchLineTypeToken(PurchInvLine.Type));
        JsonReq.Add('no', PurchInvLine."No.");
        JsonReq.Add('description', PurchInvLine.Description);
        JsonReq.Add('vendor_item_no', PurchInvLine."Vendor Item No.");
        JsonReq.Add('source_document_type', 'Purch. Inv. Line');
        JsonReq.Add('source_document_no', PurchInvLine."Document No.");
        JsonReq.Add('source_line_no', PurchInvLine."Line No.");
        JsonReq.Add('posting_date', PostingDateTxt);
        JsonReq.WriteTo(ReqBody);

        HttpContent.WriteFrom(ReqBody);
        HttpContent.GetHeaders(HttpHeaders);
        HttpHeaders.Clear();
        HttpHeaders.Add('Content-Type', 'application/json');

        ServiceUrl := NormalizeUtilesIAHistoryUrl(CompanyInfo."UtilesIA Service URL");
        HttpClient.Timeout := 5000;
        if not HttpClient.Post(ServiceUrl, HttpContent, HttpResponse) then
            Error('No se pudo conectar con UtilesIA.');
        if not HttpResponse.IsSuccessStatusCode() then begin
            HttpResponse.Content().ReadAs(RespBody);
            Error('UtilesIA devolvió error al sincronizar histórico: %1', CopyStr(RespBody, 1, 500));
        end;
    end;



    local procedure NormalizeUtilesIAHistoryUrl(BaseUrl: Text): Text
    var
        U: Text;
        Len: Integer;
    begin
        U := DelChr(BaseUrl, '<>', ' ');
        if U = '' then
            exit('');

        Len := StrLen(U);
        while (Len > 0) and (CopyStr(U, Len, 1) = '/') do begin
            U := CopyStr(U, 1, Len - 1);
            Len := Len - 1;
        end;

        if (StrLen(U) >= 13) and (CopyStr(U, StrLen(U) - 12, 13) = '/process-json') then
            U := CopyStr(U, 1, StrLen(U) - 13);
        if (StrLen(U) >= 8) and (CopyStr(U, StrLen(U) - 7, 8) = '/process') then
            U := CopyStr(U, 1, StrLen(U) - 8);

        exit(U + '/history/upsert');
    end;

    procedure FindCustomerLinesForAmount(var CustLedgerEntry: Record "Cust. Ledger Entry"; ImporteALiquidar: Decimal; var SelectedEntryNos: List of [Integer]): Boolean
    var
        LinesJson: JsonArray;
        ErrorText: Text;
    begin
        Clear(SelectedEntryNos);
        if ImporteALiquidar = 0 then
            Error('No hay cantidad disponible para liquidar.');

        BuildCustomerLinesJson(CustLedgerEntry, LinesJson);
        if LinesJson.Count() = 0 then
            Error('No hay líneas pendientes para evaluar.');

        exit(CallSettlementMatch(LinesJson, ImporteALiquidar, SelectedEntryNos, ErrorText));
    end;

    procedure FindVendorLinesForAmount(var VendorLedgerEntry: Record "Vendor Ledger Entry"; ImporteALiquidar: Decimal; var SelectedEntryNos: List of [Integer]): Boolean
    var
        LinesJson: JsonArray;
        ErrorText: Text;
    begin
        Clear(SelectedEntryNos);
        if ImporteALiquidar = 0 then
            Error('No hay cantidad disponible para liquidar.');

        BuildVendorLinesJson(VendorLedgerEntry, LinesJson);
        if LinesJson.Count() = 0 then
            Error('No hay líneas pendientes para evaluar.');

        exit(CallSettlementMatch(LinesJson, ImporteALiquidar, SelectedEntryNos, ErrorText));
    end;

    procedure ClearCustomerAmountsToApply(var CustLedgerEntry: Record "Cust. Ledger Entry")
    begin
        if CustLedgerEntry.FindSet() then
            repeat
                if (CustLedgerEntry."Amount to Apply" <> 0) or (CustLedgerEntry."Applies-to ID" <> '') then begin
                    if CustLedgerEntry."Amount to Apply" <> 0 then
                        CustLedgerEntry.Validate("Amount to Apply", 0);
                    if CustLedgerEntry."Applies-to ID" <> '' then
                        CustLedgerEntry.Validate("Applies-to ID", '');
                    CODEUNIT.Run(CODEUNIT::"Cust. Entry-Edit", CustLedgerEntry);
                end;
            until CustLedgerEntry.Next() = 0;
    end;

    procedure ClearVendorAmountsToApply(var VendorLedgerEntry: Record "Vendor Ledger Entry")
    begin
        if VendorLedgerEntry.FindSet() then
            repeat
                if (VendorLedgerEntry."Amount to Apply" <> 0) or (VendorLedgerEntry."Applies-to ID" <> '') then begin
                    if VendorLedgerEntry."Amount to Apply" <> 0 then
                        VendorLedgerEntry.Validate("Amount to Apply", 0);
                    if VendorLedgerEntry."Applies-to ID" <> '' then
                        VendorLedgerEntry.Validate("Applies-to ID", '');
                    CODEUNIT.Run(CODEUNIT::"Vend. Entry-Edit", VendorLedgerEntry);
                end;
            until VendorLedgerEntry.Next() = 0;
    end;

    procedure ApplyCustomerAmountsToApply(SelectedEntryNos: List of [Integer])
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
        EntryNo: Integer;
    begin
        foreach EntryNo in SelectedEntryNos do
            if CustLedgerEntry.Get(EntryNo) then begin
                CustLedgerEntry.CalcFields("Remaining Amount");
                CustLedgerEntry.Validate("Amount to Apply", CustLedgerEntry."Remaining Amount");
                CODEUNIT.Run(CODEUNIT::"Cust. Entry-Edit", CustLedgerEntry);
            end;
    end;

    procedure ApplyVendorAmountsToApply(SelectedEntryNos: List of [Integer])
    var
        VendorLedgerEntry: Record "Vendor Ledger Entry";
        EntryNo: Integer;
    begin
        foreach EntryNo in SelectedEntryNos do
            if VendorLedgerEntry.Get(EntryNo) then begin
                VendorLedgerEntry.CalcFields("Remaining Amount");
                VendorLedgerEntry.Validate("Amount to Apply", VendorLedgerEntry."Remaining Amount");
                CODEUNIT.Run(CODEUNIT::"Vend. Entry-Edit", VendorLedgerEntry);
            end;
    end;

    procedure SetCustomerApplIds(SelectedEntryNos: List of [Integer]; var ApplyingCustLedgerEntry: Record "Cust. Ledger Entry"; AppliesToId: Code[50])
    var
        CustLedgerEntry: Record "Cust. Ledger Entry";
        CustEntrySetApplID: Codeunit "Cust. Entry-SetAppl.ID";
        EntryNo: Integer;
    begin
        foreach EntryNo in SelectedEntryNos do
            if CustLedgerEntry.Get(EntryNo) then
                CustEntrySetApplID.SetApplId(CustLedgerEntry, ApplyingCustLedgerEntry, AppliesToId);
    end;

    procedure SetVendorApplIds(SelectedEntryNos: List of [Integer]; var ApplyingVendorLedgerEntry: Record "Vendor Ledger Entry"; AppliesToId: Code[50])
    var
        VendorLedgerEntry: Record "Vendor Ledger Entry";
        VendEntrySetApplID: Codeunit "Vend. Entry-SetAppl.ID";
        EntryNo: Integer;
    begin
        foreach EntryNo in SelectedEntryNos do
            if VendorLedgerEntry.Get(EntryNo) then
                VendEntrySetApplID.SetApplId(VendorLedgerEntry, ApplyingVendorLedgerEntry, AppliesToId);
    end;

    local procedure BuildCustomerLinesJson(var CustLedgerEntry: Record "Cust. Ledger Entry"; var LinesJson: JsonArray)
    var
        LineObj: JsonObject;
    begin
        Clear(LinesJson);
        if CustLedgerEntry.FindSet() then
            repeat
                CustLedgerEntry.CalcFields("Remaining Amount");
                if CustLedgerEntry."Remaining Amount" <> 0 then begin
                    Clear(LineObj);
                    LineObj.Add('entry_no', CustLedgerEntry."Entry No.");
                    LineObj.Add('document_no', CustLedgerEntry."Document No.");
                    LineObj.Add('remaining_amount', CustLedgerEntry."Remaining Amount");
                    LineObj.Add('description', CustLedgerEntry.Description);
                    LineObj.Add('posting_date', FormatSettlementDateIso(CustLedgerEntry."Posting Date"));
                    LineObj.Add('due_date', FormatSettlementDateIso(CustLedgerEntry."Due Date"));
                    LinesJson.Add(LineObj);
                end;
            until CustLedgerEntry.Next() = 0;
    end;

    local procedure BuildVendorLinesJson(var VendorLedgerEntry: Record "Vendor Ledger Entry"; var LinesJson: JsonArray)
    var
        LineObj: JsonObject;
    begin
        Clear(LinesJson);
        if VendorLedgerEntry.FindSet() then
            repeat
                VendorLedgerEntry.CalcFields("Remaining Amount");
                if VendorLedgerEntry."Remaining Amount" <> 0 then begin
                    Clear(LineObj);
                    LineObj.Add('entry_no', VendorLedgerEntry."Entry No.");
                    LineObj.Add('document_no', VendorLedgerEntry."Document No.");
                    LineObj.Add('remaining_amount', VendorLedgerEntry."Remaining Amount");
                    LineObj.Add('description', VendorLedgerEntry.Description);
                    LineObj.Add('posting_date', FormatSettlementDateIso(VendorLedgerEntry."Posting Date"));
                    LineObj.Add('due_date', FormatSettlementDateIso(VendorLedgerEntry."Due Date"));
                    LinesJson.Add(LineObj);
                end;
            until VendorLedgerEntry.Next() = 0;
    end;

    local procedure CallSettlementMatch(LinesJson: JsonArray; ImporteALiquidar: Decimal; var SelectedEntryNos: List of [Integer]; var ErrorText: Text): Boolean
    var
        CompanyInfo: Record "Company Information";
        HttpClient: HttpClient;
        HttpContent: HttpContent;
        HttpHeaders: HttpHeaders;
        HttpResponse: HttpResponseMessage;
        JsonReq: JsonObject;
        JsonRoot: JsonObject;
        Tok: JsonToken;
        ReqBody: Text;
        RespBody: Text;
        ServiceUrl: Text;
        EntryNoTok: JsonToken;
        EntryNo: Integer;
        Found: Boolean;
        TimeoutMs: Integer;
    begin
        Clear(SelectedEntryNos);
        Clear(ErrorText);

        GetCompanyInformationForLLM(CompanyInfo);
        CompanyInfo.TestField("UtilesIA Service URL");

        Clear(JsonReq);
        JsonReq.Add('target_amount', ImporteALiquidar);
        JsonReq.Add('tolerance', 0.01);
        JsonReq.Add('max_results', 3);
        JsonReq.Add('max_lines', 80);
        JsonReq.Add('use_llm', CompanyInfo."LLM Endpoint URL" <> '');
        if CompanyInfo."LLM Endpoint URL" <> '' then begin
            JsonReq.Add('api_url', CompanyInfo."LLM Endpoint URL");
            JsonReq.Add('model_name', CompanyInfo."LLM Model Name");
        end;
        JsonReq.Add('lines', LinesJson);
        JsonReq.WriteTo(ReqBody);

        ServiceUrl := NormalizeUtilesIASettlementUrl(CompanyInfo."UtilesIA Service URL");
        HttpContent.WriteFrom(ReqBody);
        HttpContent.GetHeaders(HttpHeaders);
        HttpHeaders.Clear();
        HttpHeaders.Add('Content-Type', 'application/json');

        TimeoutMs := CompanyInfo."LLM Request Timeout (ms)";
        if TimeoutMs <= 0 then
            TimeoutMs := 120000;
        HttpClient.Timeout := TimeoutMs;

        if not HttpClient.Post(ServiceUrl, HttpContent, HttpResponse) then
            Error('No se pudo conectar con UtilesIA.');

        HttpResponse.Content().ReadAs(RespBody);
        if not HttpResponse.IsSuccessStatusCode() then
            Error('UtilesIA devolvió HTTP %1: %2', HttpResponse.HttpStatusCode(), CopyStr(RespBody, 1, 500));

        if not JsonRoot.ReadFrom(RespBody) then
            Error('Respuesta UtilesIA no es JSON válido.');

        Found := false;
        if JsonRoot.Get('found', Tok) and Tok.IsValue() and not Tok.AsValue().IsNull() then
            Found := Tok.AsValue().AsBoolean();
        if not Found then begin
            if JsonRoot.Get('error', Tok) and Tok.IsValue() and not Tok.AsValue().IsNull() then
                ErrorText := Tok.AsValue().AsText()
            else
                ErrorText := 'No se encontró ninguna combinación que sume el importe indicado.';
            Error(ErrorText);
        end;

        if not JsonRoot.Get('selected_entry_nos', Tok) then
            Error('UtilesIA no devolvió selected_entry_nos.');
        foreach EntryNoTok in Tok.AsArray() do begin
            EntryNo := EntryNoTok.AsValue().AsInteger();
            SelectedEntryNos.Add(EntryNo);
        end;

        exit(SelectedEntryNos.Count() > 0);
    end;

    local procedure NormalizeUtilesIASettlementUrl(BaseUrl: Text): Text
    var
        U: Text;
        Len: Integer;
    begin
        U := DelChr(BaseUrl, '<>', ' ');
        if U = '' then
            exit('');

        Len := StrLen(U);
        while (Len > 0) and (CopyStr(U, Len, 1) = '/') do begin
            U := CopyStr(U, 1, Len - 1);
            Len := Len - 1;
        end;

        if (StrLen(U) >= 24) and (CopyStr(U, StrLen(U) - 23, 24) = '/settlement/match-lines') then
            exit(U);

        if (StrLen(U) >= 13) and (CopyStr(U, StrLen(U) - 12, 13) = '/process-json') then
            U := CopyStr(U, 1, StrLen(U) - 13);

        if (StrLen(U) >= 8) and (CopyStr(U, StrLen(U) - 7, 8) = '/process') then
            U := CopyStr(U, 1, StrLen(U) - 8);

        exit(U + '/settlement/match-lines');
    end;

    local procedure FormatSettlementDateIso(Value: Date): Text
    begin
        if Value = 0D then
            exit('');
        exit(Format(Value, 0, '<Year4>-<Month,2>-<Day,2>'));
    end;
}
