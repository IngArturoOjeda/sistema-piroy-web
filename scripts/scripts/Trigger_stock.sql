USE [piroy]
GO

/****** Object:  Trigger [dbo].[TR_STOCK_CAMBIO]    Script Date: 14-Oct-26 11:44:37 AM ******/
SET ANSI_NULLS ON
GO

SET QUOTED_IDENTIFIER ON
GO


CREATE TRIGGER [dbo].[TR_STOCK_CAMBIO]
ON [dbo].[STOCK]
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;

    DECLARE @ArticulosAfectados TABLE (art_cod NUMERIC(18,0) PRIMARY KEY);

    INSERT INTO @ArticulosAfectados (art_cod)
    -- INSERT: fila nueva (esta en inserted, no en deleted)
    SELECT i.art_cod
    FROM inserted i
    WHERE i.art_cod IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM deleted d WHERE d.sto_id = i.sto_id)

    UNION

    -- UPDATE: marca el art_cod NUEVO, si cambio cantidad o si cambio art_cod
    SELECT i.art_cod
    FROM inserted i
    INNER JOIN deleted d ON d.sto_id = i.sto_id
    WHERE i.art_cod IS NOT NULL
      AND (
            ISNULL(i.sto_cantidad, 0) <> ISNULL(d.sto_cantidad, 0)
            OR ISNULL(i.art_cod, 0) <> ISNULL(d.art_cod, 0)
      )

    UNION

    -- UPDATE: marca tambien el art_cod ANTERIOR, si cambio cantidad o si cambio art_cod
    SELECT d.art_cod
    FROM inserted i
    INNER JOIN deleted d ON d.sto_id = i.sto_id
    WHERE d.art_cod IS NOT NULL
      AND (
            ISNULL(i.sto_cantidad, 0) <> ISNULL(d.sto_cantidad, 0)
            OR ISNULL(i.art_cod, 0) <> ISNULL(d.art_cod, 0)
      )

    UNION

    -- DELETE: fila eliminada (esta en deleted, no en inserted)
    SELECT d.art_cod
    FROM deleted d
    WHERE d.art_cod IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM inserted i WHERE i.sto_id = d.sto_id);

    -- Los que ya tienen historial: incrementan version_actual
    UPDATE C
    SET C.version_actual = C.version_actual + 1,
        C.fecha_cambio = GETDATE()
    FROM CAMBIOS_STOCK C
    INNER JOIN @ArticulosAfectados A
        ON A.art_cod = C.art_cod;

    -- Los que todavia no existen: se insertan como version 1
    INSERT INTO CAMBIOS_STOCK (art_cod, version_actual, version_enviada, fecha_cambio)
    SELECT A.art_cod, 1, 0, GETDATE()
    FROM @ArticulosAfectados A
    WHERE NOT EXISTS (
        SELECT 1 FROM CAMBIOS_STOCK C WHERE C.art_cod = A.art_cod
    );
END;
GO

ALTER TABLE [dbo].[STOCK] ENABLE TRIGGER [TR_STOCK_CAMBIO]
GO


