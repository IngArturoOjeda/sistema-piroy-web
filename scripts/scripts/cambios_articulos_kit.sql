USE [piroy]
GO

/****** Object:  Table [dbo].[CAMBIOS_ARTICULOS_KIT]    Script Date: 14-Oct-26 11:34:38 AM ******/
SET ANSI_NULLS ON
GO

SET QUOTED_IDENTIFIER ON
GO

CREATE TABLE [dbo].[CAMBIOS_ARTICULOS_KIT](
	[art_codkit] [numeric](18, 0) NOT NULL,
	[version_actual] [int] NOT NULL,
	[version_enviada] [int] NOT NULL,
	[fecha_cambio] [datetime] NOT NULL,
	[fecha_sincronizacion] [datetime] NULL,
 CONSTRAINT [PK_CAMBIOS_ARTICULOS_KIT] PRIMARY KEY CLUSTERED 
(
	[art_codkit] ASC
)WITH (PAD_INDEX = OFF, STATISTICS_NORECOMPUTE = OFF, IGNORE_DUP_KEY = OFF, ALLOW_ROW_LOCKS = ON, ALLOW_PAGE_LOCKS = ON) ON [PRIMARY]
) ON [PRIMARY]
GO

ALTER TABLE [dbo].[CAMBIOS_ARTICULOS_KIT] ADD  DEFAULT ((1)) FOR [version_actual]
GO

ALTER TABLE [dbo].[CAMBIOS_ARTICULOS_KIT] ADD  DEFAULT ((0)) FOR [version_enviada]
GO

ALTER TABLE [dbo].[CAMBIOS_ARTICULOS_KIT] ADD  DEFAULT (getdate()) FOR [fecha_cambio]
GO


