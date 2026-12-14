<?php

namespace App\Http\Controllers\Api;

use App\Http\Controllers\Controller;
use App\Models\AuditLog;
use Illuminate\Http\Request;

class SecurityController extends Controller
{
    public function auditLogs(Request $request)
    {
        $limit = min(max((int) $request->input('limit', 50), 1), 100);

        $logs = AuditLog::query()
            ->orderByDesc('log_id')
            ->paginate($limit);

        return response()->json($logs);
    }
}
