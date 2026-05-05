codeunit 50020 "LLM Import Management"
{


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

    procedure CallUtilesIAProcess(Base64Pdf: Text; var PurchaseHistoryLines: JsonArray; var CompanyInfo: Record "Company Information"; var AssistantText: Text): Boolean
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

        exit(true);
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
            Qty := GetJsonDecimal(Obj, 'quantity');
            if Qty = 0 then
                Qty := GetJsonDecimal(Obj, 'cantidad');
            Buf.Quantity := Qty;
            Cost := GetJsonDecimal(Obj, 'directUnitCost');
            if Cost = 0 then
                Cost := GetJsonDecimal(Obj, 'precioNeto');
            if Cost = 0 then
                Cost := GetJsonDecimal(Obj, 'netUnitCost');
            if Cost = 0 then
                Cost := GetJsonDecimal(Obj, 'precioUnitario');
            if Cost = 0 then
                Cost := GetJsonDecimal(Obj, 'unitPrice');
            Buf."Direct Unit Cost" := Cost;

            DtoPct := GetJsonDecimal(Obj, 'lineDiscountPct');
            if DtoPct = 0 then
                DtoPct := GetJsonDecimal(Obj, 'line_discount_pct');
            if DtoPct = 0 then
                DtoPct := GetJsonDecimal(Obj, 'dto');
            if DtoPct = 0 then
                DtoPct := GetJsonDecimal(Obj, 'documentDiscountPct');
            If DtoPct < 0 Then DtoPct := DtoPct * -1;
            Buf."Line discount %" := DtoPct;

            VItem := GetJsonText(Obj, 'vendorItemNo');
            if VItem = '' then
                VItem := GetJsonText(Obj, 'codigoProveedor');
            Buf."Vendor Item No." := CopyStr(VItem, 1, MaxStrLen(Buf."Vendor Item No."));
            ApplyLineTypeAndNoFromJson(Obj, Buf);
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
          '{"description":"texto","quantity":0,"directUnitCost":0,"lineDiscountPct":0,"vendorItemNo":""}. ' +
          'directUnitCost preferiblemente precio neto unitario (columna Neto); si es precio bruto, rellenar lineDiscountPct (ej. 20 para 20%). ' +
          'Cantidades en punto decimal estándar.');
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
}
