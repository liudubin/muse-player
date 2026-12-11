# 自托管服务器接口笔记（M3）

对应版本：Subsonic API 1.16.1（Navidrome 等兼容）；Jellyfin 的 OpenAPI 文档 `jellyfin-openapi-stable.json`，版本 12.4.0（2026-12-11 读取）。实现前如果服务器版本差异大，以服务器自己的 `/openapi` 为准。

## 共同约定

- 远端 `Track.coverPath` 存的是封面引用（Subsonic 的 `coverArt`、Jellyfin 的条目标识），不是文件路径；用来源的 `coverUri` 解析成地址。
- 播放地址在播放前才解析（`resolvePlayable`）。带凭据的地址可能过期，也可能带认证头。
- 密码与令牌只在运行时存在：不进地址（能用头就用头）、不进日志、异常和 `toString`。
- 歌单移除统一按位置：界面看到的位置。Subsonic 直接收位置；Jellyfin 要先把位置换成歌单条目标识。

## Subsonic（1.16.1）

- 认证参数：`u`、`t = md5(密码 + 盐)`、`s`（盐）、`v`、`c`（客户端名）、`f=json`。
- `Uri` 没有多值查询参数的入口，查询串自己拼并逐项编码。
- 浏览：`getAlbumList2.view?type=newest&size&offset`、`getAlbum.view?id`（带 `song`）、`getArtists.view`（按 `index` 分组）、`getArtist.view?id`、`search3.view?query&albumCount&artistCount&songCount`。
- 歌单：`getPlaylists.view`、`getPlaylist.view?id`（带 `entry`）、`createPlaylist.view?name&songId…`（不返回标识，建完重新拉列表认出新的那份）、`updatePlaylist.view?playlistId&songIdToAdd…&songIndexToRemove…`。
- 播放：`stream.view?id`；封面：`getCoverArt.view?id&size`。
- 队列：`savePlayQueue.view?id…&current&positionMs`、`getPlayQueue.view`（没有时 `playQueue` 缺失或为空）。
- 只有一条记录时有些实现写成对象而不是数组，解析要容错。
- 错误码：40 用户名或密码不对，41 不支持这种登录方式，10/20/30 参数或权限类，50 没权限，60/70 找不到，0 服务器错误。

## Jellyfin（OpenAPI 12.4.0 核对）

- 登录：`POST /Users/AuthenticateByName`，请求体 `{"Username","Pw"}`，响应 `{"User","AccessToken","ServerId"}`。请求头 `Authorization: MediaBrowser Client="…", Device="…", DeviceId="…", Version="…"`；登录后所有请求再加 `Token="…"`。
- 公共信息：`GET /System/Info/Public`（不需要登录）。
- 用户的音乐库：`GET /UserViews?userId=`，取 `CollectionType == "music"` 的视图；浏览时带上 `parentId` 才不会把电影也算进来。
- 通用查询 `GET /Items`：`userId`、`parentId`、`includeItemTypes`、`recursive`、`searchTerm`、`sortBy`、`sortOrder`、`startIndex`、`limit`、`fields`、`albumArtistIds`。最近添加的专辑：`includeItemTypes=MusicAlbum&sortBy=DateCreated&sortOrder=Descending`；艺人的专辑：`albumArtistIds=…&includeItemTypes=MusicAlbum`；歌单列表：`includeItemTypes=Playlist&recursive=true`（没有专用的歌单列表端点）。
- 艺人：`GET /Artists?userId=&recursive=true`。单条目：`GET /Items/{itemId}?userId=`。专辑曲目：`GET /Items?parentId={albumId}&sortBy=ParentIndexNumber,IndexNumber`。
- 歌单：`POST /Playlists?userId&name&ids`（参数在查询串里，响应 `{"Id"}`）；`POST /Playlists/{id}/Items?userId&ids`；`GET /Playlists/{id}/Items?userId`（条目带 `PlaylistItemId`）；`DELETE /Playlists/{id}/Items?entryIds=…`（用的是 `PlaylistItemId`）。
- 播放：`GET /Videos/{itemId}/stream?static=true&userId&deviceId`，带认证头，不转码；`/Audio/{itemId}/universal` 是转码流，服务器不支持原格式时再考虑。
- 封面：`GET /Items/{itemId}/Images/Primary?fillWidth&quality`，公开端点，不需要令牌。
- 续播：`POST /UserItems/{itemId}/UserData?userId`，请求体 `{"PlaybackPositionTicks"}`；`GET /Sessions?controllableByUserId&activeWithinSeconds` 读其它设备正在播放的条目和进度。时间是「刻」，一刻 100 纳秒。
- 条目字段：`Name`、`Id`、`Type`、`Album`、`AlbumId`、`AlbumArtist`、`AlbumArtists`、`Artists`、`ParentIndexNumber`（碟号）、`IndexNumber`（音轨号）、`ProductionYear`、`RunTimeTicks`、`Genres`、`MediaSources[].Bitrate`（比特每秒）、`MediaSources[].Size`、`UserData.PlaybackPositionTicks`、`UserData.PlayCount`、`UserData.LastPlayedDate`、`DateCreated`、`ChildCount`、`SongCount`、`PlaylistItemId`。

## 测试约定

- `http.Response` 用字符串构造时按响应头里的字符集编码，没有声明就按 latin1，遇到中文会抛异常。带中文的响应统一走声明了 `application/json; charset=utf-8` 的辅助函数。
